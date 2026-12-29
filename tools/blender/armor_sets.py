"""Customisable survivor armour sets -> assets/models/armor_sets.glb

Four original sets for the Armory screen, each a kit of parts in its joint's
local space (same conventions as characters.py: head pivot has the skull
centre at (0, 0.1, 0) facing -z; spine chest from y 0 to 0.6; shoulder ->
elbow 0.30 down; elbow -> hand 0.29 down; knee pivot at the knee; hip pivot at
the hip joint). Part names: <set>_<Part> with Part in Helmet, Visor, Chest,
Pauldron (right; mirrored for the left), Gauntlet, KneePad, Thigh, Pack, Cape.

  wolf      heavy blackened plate: a beast-skull helm with a snout, fangs and
            swept horns, slit eyes, spiked pauldrons, clawed gauntlets, cape
  vanguard  rounded powered armour: big wraparound visor, bulky chest and
            collar, smooth pauldrons, thigh plates, thruster pack
  shade     a skin-tight suit (the body itself takes the paint) with glowing
            circular nodes at the collar, chest, shoulders, wrists and knees
  synchro   a glossy plugsuit: angular interface clips at the temples, a chest
            plate with a round core, wrist bands, knee and hip panels

Materials swapped in game: Armor (primary paint), Trim (secondary paint),
Visor (glow colour). Dark and Fang are kept.
"""
import bpy, bmesh, math, os
from mathutils import Vector
exec(open(r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project\tools\blender\common.py").read())

ARMOR = material("Armor", (0.4, 0.42, 0.45), 0.4, 0.7)
TRIM = material("Trim", (0.55, 0.12, 0.08), 0.45, 0.4)
DARK = material("Dark", (0.05, 0.05, 0.055), 0.5, 0.4)
FANG = material("Fang", (0.75, 0.7, 0.6), 0.5, 0.0)
HAIR = material("Hair", (0.12, 0.08, 0.05), 0.55, 0.0)
VISOR = material("Visor", (1.0, 0.75, 0.2), 0.15, 0.0, emit=(1.0, 0.7, 0.2), emit_strength=3.0)


def cone(name, col, a, b, r, mat, verts=10):
    return cylinder(name, col, a, b, r, 0.0005, mat, verts=verts)


def open_shell(name, col, center, radius, scale, mat, face=True, neck=-0.1, thick=0.012):
    """A helmet shell: sphere with the neck (and optionally the face) cut open."""
    sh = sphere(name, col, center, radius, mat, scale=scale, segs=24)
    bpy.ops.object.select_all(action="DESELECT")
    sh.select_set(True)
    bpy.context.view_layer.objects.active = sh
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    bm = bmesh.new()
    bm.from_mesh(sh.data)
    kill = [v for v in bm.verts if v.co.z < neck or (face and v.co.y > 0.03 and -0.09 < v.co.z < 0.045 and abs(v.co.x) < 0.1)]
    bmesh.ops.delete(bm, geom=kill, context="VERTS")
    bm.to_mesh(sh.data)
    bm.free()
    m = sh.modifiers.new("Solid", "SOLIDIFY")
    m.thickness = thick
    return sh


def front_band(name, col, center, radius, scale, mat, keep_y=0.03):
    """The front part of a squashed sphere: a curved visor band."""
    v = sphere(name, col, center, radius, mat, scale=scale, segs=24)
    bm = bmesh.new()
    bm.from_mesh(v.data)
    bmesh.ops.delete(bm, geom=[q for q in bm.verts if q.co.y < keep_y], context="VERTS")
    bm.to_mesh(v.data)
    bm.free()
    return v


def node(name, col, center, normal, r, depth=0.012):
    """A glowing round node (disc) facing `normal`, with a dark rim."""
    c = Vector(center)
    n = Vector(normal).normalized()
    return [cylinder(name + "Rim", col, tuple(c - n * depth * 0.5), tuple(c + n * depth * 0.4), r * 1.35, r * 1.3, DARK, verts=18),
        cylinder(name, col, tuple(c + n * depth * 0.4), tuple(c + n * depth * 0.9), r, r * 0.9, VISOR, verts=18)]


# ---------------------------------------------------------------- Wolfplate
def wolf(col):
    p = [open_shell("Helm", col, (0, 0.13, 0.01), 0.15, (0.98, 1.0, 1.12), ARMOR, face=False, neck=-0.09)]
    # Snout: a tapering muzzle out over the face, with a ridge and fangs.
    p.append(loft("Snout", col, [(-0.06, 0.1, 0.0, 0.16), (-0.16, 0.075, 0.02, 0.13), (-0.25, 0.04, 0.04, 0.095)], ARMOR, ring=16, power=2.4))
    p.append(box("Ridge", col, (0, 0.17, -0.12), (0.025, 0.03, 0.2), TRIM, bevel=0.006, rot=(-0.25, 0, 0)))
    for sx in (-1, 1):
        for k in range(3):
            p.append(cone("Fang", col, (sx * (0.025 + k * 0.022), 0.045, -0.235 + k * 0.04), (sx * (0.025 + k * 0.022), -0.005, -0.235 + k * 0.04), 0.008, FANG, verts=6))
        # Horns sweeping back and up in three segments.
        a = Vector((sx * 0.1, 0.2, 0.0))
        for seg, (d, r0, r1) in enumerate((((sx * 0.07, 0.06, 0.05), 0.026, 0.02), ((sx * 0.05, 0.06, 0.09), 0.02, 0.013), ((sx * 0.01, 0.07, 0.1), 0.013, 0.003))):
            b = a + Vector(d)
            p.append(cylinder("Horn", col, tuple(a), tuple(b), r0, r1, DARK, verts=10))
            a = b
    join(p, "wolf_Helmet")
    # Slit eyes glowing under a heavy brow.
    p = [box("Eye", col, (sx * 0.05, 0.12, -0.15), (0.05, 0.012, 0.02), VISOR, rot=(0, 0, sx * 0.25)) for sx in (-1, 1)]
    join(p, "wolf_Visor")
    # Chest: layered breastplate with a central ridge, gorget and a wolf-head boss.
    p = []
    for i, (y, w) in enumerate(((0.46, 0.42), (0.33, 0.4), (0.21, 0.36), (0.1, 0.33))):
        p.append(box("Plate", col, (0, y, -0.14 - (0.02 if i == 0 else 0.0)), (w, 0.14 if i == 0 else 0.11, 0.09), ARMOR, bevel=0.015, rot=(0.15 if i == 0 else 0.0, 0, 0)))
    p.append(box("Keel", col, (0, 0.3, -0.2), (0.04, 0.4, 0.04), TRIM, bevel=0.008, rot=(0.0, 0, 0)))
    p.append(box("Back", col, (0, 0.32, 0.13), (0.38, 0.44, 0.08), ARMOR, bevel=0.015))
    p.append(cylinder("Gorget", col, (0, 0.53, 0), (0, 0.66, 0), 0.15, 0.12, DARK, verts=18))
    p += [box("Side", col, (sx * 0.22, 0.3, 0.0), (0.06, 0.34, 0.24), ARMOR, bevel=0.012) for sx in (-1, 1)]
    p.append(sphere("Boss", col, (0, 0.4, -0.215), 0.045, TRIM, scale=(1.0, 1.0, 0.5)))
    join(p, "wolf_Chest")
    # Pauldron: a huge dome with three spikes and layered lames.
    p = [sphere("Dome", col, (0.03, 0.04, 0), 0.13, ARMOR, scale=(1.2, 0.75, 1.25), segs=16)]
    for i in range(2):
        p.append(sphere("Lame", col, (0.05, -0.06 - i * 0.05, 0), 0.11 - i * 0.012, ARMOR, scale=(1.2, 0.4, 1.2), segs=14))
    for k, z in enumerate((-0.07, 0.0, 0.07)):
        p.append(cone("Spike", col, (0.05, 0.12, z), (0.09 + 0.02 * (k == 1), 0.25 + 0.04 * (k == 1), z * 1.3), 0.025, DARK))
    join(p, "wolf_Pauldron")
    # Gauntlet: a flared vambrace and long claws past the knuckles.
    p = [cylinder("Vamb", col, (0, -0.05, 0), (0, -0.25, 0), 0.07, 0.055, ARMOR, verts=14),
        cylinder("Flare", col, (0, -0.04, 0), (0, -0.07, 0), 0.085, 0.07, TRIM, verts=14)]
    for k in range(3):
        x = -0.025 + k * 0.025
        p.append(cone("Claw", col, (x, -0.3, -0.03), (x, -0.42, -0.06), 0.009, DARK, verts=6))
    join(p, "wolf_Gauntlet")
    p = [cone("KneeSpike", col, (0, 0.0, -0.06), (0, 0.02, -0.15), 0.05, ARMOR, verts=12),
        box("Greave", col, (0, -0.21, -0.065), (0.12, 0.3, 0.05), ARMOR, bevel=0.012)]
    join(p, "wolf_KneePad")
    p = [box("Tasset", col, (0, -0.15, -0.09), (0.15, 0.22, 0.04), ARMOR, bevel=0.01, rot=(-0.12, 0, 0))]
    join(p, "wolf_Thigh")
    # Cape: a heavy cloth hanging from the shoulders, torn at the hem.
    bm = bmesh.new()
    rows, cols_n = 8, 9
    vs = []
    for r in range(rows):
        row = []
        y = 0.56 - r * 0.15
        for c in range(cols_n):
            u = c / (cols_n - 1) - 0.5
            spread = 0.26 + r * 0.03
            hem = 0.0 if r < rows - 1 else (0.05 * math.sin(c * 2.7) + 0.04)
            row.append(bm.verts.new(G(u * 2 * spread, y + hem, 0.2 + r * 0.025 + 0.04 * math.cos(u * 3.0))))
        vs.append(row)
    for r in range(rows - 1):
        for c in range(cols_n - 1):
            if r == rows - 2 and c % 3 == 1:
                continue # tears in the hem
            bm.faces.new((vs[r][c], vs[r][c + 1], vs[r + 1][c + 1], vs[r + 1][c]))
    cape = mesh_object("wolf_Cape", bm, col, TRIM, smooth=True)
    s = cape.modifiers.new("Solid", "SOLIDIFY")
    s.thickness = 0.01


# ---------------------------------------------------------------- Vanguard
def vanguard(col):
    p = [open_shell("Shell", col, (0, 0.12, 0.01), 0.16, (1.0, 1.0, 1.1), ARMOR, face=True, neck=-0.11, thick=0.016)]
    p.append(box("Chin", col, (0, 0.0, -0.13), (0.13, 0.06, 0.05), ARMOR, bevel=0.02))
    for sx in (-1, 1):
        p.append(cylinder("Ear", col, (sx * 0.15, 0.1, 0.0), (sx * 0.175, 0.1, 0.0), 0.05, 0.045, TRIM, verts=16))
        p.append(box("Cheek", col, (sx * 0.1, 0.04, -0.1), (0.05, 0.08, 0.06), ARMOR, bevel=0.015, rot=(0, sx * 0.4, 0)))
    p.append(box("Fin", col, (0.0, 0.28, 0.04), (0.02, 0.02, 0.16), TRIM, bevel=0.006))
    join(p, "vanguard_Helmet")
    v = front_band("Visor", col, (0, 0.11, -0.01), 0.15, (0.95, 0.5, 1.02), VISOR, keep_y=0.05)
    v.name = "vanguard_Visor"
    join([v], "vanguard_Visor") # bakes the scale into the mesh
    p = [sphere("Pec", col, (0, 0.4, -0.04), 0.22, ARMOR, scale=(1.1, 0.68, 0.72), segs=20),
        box("Abs", col, (0, 0.17, -0.12), (0.28, 0.16, 0.08), DARK, bevel=0.02),
        box("Ab1", col, (0, 0.2, -0.155), (0.22, 0.05, 0.03), ARMOR, bevel=0.01),
        box("Ab2", col, (0, 0.13, -0.15), (0.2, 0.05, 0.03), ARMOR, bevel=0.01),
        cylinder("Collar", col, (0, 0.55, 0.0), (0, 0.66, 0.0), 0.17, 0.15, ARMOR, verts=20),
        box("Stripe", col, (0.1, 0.45, -0.21), (0.08, 0.02, 0.02), TRIM, bevel=0.004)]
    join(p, "vanguard_Chest")
    p = [sphere("Pad", col, (0.04, 0.0, 0), 0.12, ARMOR, scale=(1.15, 0.85, 1.15), segs=18),
        box("Band", col, (0.12, -0.02, 0), (0.02, 0.06, 0.18), TRIM, bevel=0.006)]
    join(p, "vanguard_Pauldron")
    p = [cylinder("Fore", col, (0, -0.04, 0), (0, -0.27, 0), 0.07, 0.065, ARMOR, verts=18),
        box("Pad", col, (0, -0.15, -0.065), (0.06, 0.12, 0.025), TRIM, bevel=0.006)]
    join(p, "vanguard_Gauntlet")
    p = [sphere("Cap", col, (0, 0.0, -0.06), 0.08, ARMOR, scale=(1.0, 1.1, 0.6), segs=16),
        box("Shin", col, (0, -0.21, -0.065), (0.12, 0.3, 0.06), ARMOR, bevel=0.02)]
    join(p, "vanguard_KneePad")
    p = [box("Plate", col, (0, -0.18, -0.08), (0.14, 0.26, 0.05), ARMOR, bevel=0.02),
        box("Side", col, (0.08, -0.18, 0.0), (0.03, 0.24, 0.12), ARMOR, bevel=0.01)]
    join(p, "vanguard_Thigh")
    p = [box("Pack", col, (0, 0.35, 0.2), (0.32, 0.36, 0.12), ARMOR, bevel=0.025)]
    for sx in (-1, 1):
        p.append(cylinder("Nozzle", col, (sx * 0.09, 0.2, 0.25), (sx * 0.09, 0.12, 0.27), 0.04, 0.05, DARK, verts=14))
        p.append(cylinder("Glow", col, (sx * 0.09, 0.121, 0.27), (sx * 0.09, 0.119, 0.27), 0.03, 0.03, VISOR, verts=14))
    join(p, "vanguard_Pack")


# ---------------------------------------------------------------- Shade suit
def shade(col):
    p = [cylinder("Collar", col, (0, 0.54, 0), (0, 0.64, 0), 0.12, 0.105, DARK, verts=20)]
    for sx in (-1, 1):
        p += node("CollarNode", col, (sx * 0.085, 0.6, -0.08), (sx * 0.6, 0, -1), 0.018)
    p += node("ChestNode", col, (0, 0.38, -0.14), (0, 0.15, -1), 0.03)
    p += node("BeltNode", col, (0, 0.06, -0.13), (0, 0, -1), 0.022)
    p.append(box("Rib", col, (0, 0.24, -0.135), (0.02, 0.2, 0.01), DARK))
    p.append(box("Spine", col, (0, 0.32, 0.13), (0.03, 0.44, 0.015), DARK))
    p += node("BackNode", col, (0, 0.45, 0.135), (0, 0, 1), 0.025)
    join(p, "shade_Chest")
    p = node("ShoulderNode", col, (0.06, 0.02, 0.0), (1, 0.4, 0), 0.025)
    p.append(sphere("Seam", col, (0.0, 0.0, 0), 0.07, DARK, scale=(1.1, 0.25, 1.1), segs=14))
    join(p, "shade_Pauldron")
    p = [cylinder("Cuff", col, (0, -0.24, 0), (0, -0.28, 0), 0.052, 0.05, DARK, verts=16)]
    p += node("WristNode", col, (0, -0.2, -0.05), (0, 0, -1), 0.02)
    p += node("ElbowNode", col, (0.0, -0.02, 0.05), (0, 0, 1), 0.016)
    join(p, "shade_Gauntlet")
    p = node("KneeNode", col, (0, 0.0, -0.07), (0, 0, -1), 0.026)
    p.append(cylinder("Boot", col, (0, -0.32, 0), (0, -0.44, 0), 0.07, 0.072, DARK, verts=16))
    join(p, "shade_KneePad")
    p = node("HipNode", col, (0.07, -0.05, 0.0), (1, 0, 0), 0.02)
    join(p, "shade_Thigh")


# ---------------------------------------------------------------- Synchro plugsuit
def synchro(col):
    p = []
    for sx in (-1, 1):
        # Angular interface clips at the temples.
        p.append(box("Clip", col, (sx * 0.11, 0.17, -0.02), (0.02, 0.05, 0.07), TRIM, bevel=0.004, rot=(0.3, 0, sx * -0.25)))
        p.append(cone("Spur", col, (sx * 0.115, 0.2, 0.0), (sx * 0.14, 0.3, 0.05), 0.014, TRIM, verts=4))
        p.append(box("ClipLight", col, (sx * 0.122, 0.17, -0.05), (0.004, 0.02, 0.01), VISOR))
    join(p, "synchro_Helmet")
    p = [sphere("Plate", col, (0, 0.42, -0.06), 0.2, ARMOR, scale=(1.05, 0.55, 0.7), segs=20),
        cylinder("Core", col, (0, 0.38, -0.175), (0, 0.38, -0.19), 0.035, 0.03, VISOR, verts=20),
        cylinder("CoreRim", col, (0, 0.38, -0.165), (0, 0.38, -0.178), 0.05, 0.048, DARK, verts=20),
        box("Waist", col, (0, 0.12, -0.11), (0.26, 0.05, 0.05), TRIM, bevel=0.01),
        cylinder("Collar", col, (0, 0.54, 0), (0, 0.62, 0), 0.11, 0.1, ARMOR, verts=18),
        box("SpinePack", col, (0, 0.35, 0.14), (0.12, 0.3, 0.05), ARMOR, bevel=0.015)]
    for sx in (-1, 1):
        p.append(box("Stripe", col, (sx * 0.12, 0.25, -0.115), (0.03, 0.2, 0.02), TRIM, bevel=0.004, rot=(0, 0, sx * 0.15)))
    join(p, "synchro_Chest")
    p = [box("Shoulder", col, (0.04, 0.02, 0.0), (0.09, 0.05, 0.12), ARMOR, bevel=0.01, rot=(0, 0, -0.35)),
        box("Edge", col, (0.09, 0.0, 0.0), (0.02, 0.03, 0.13), TRIM, bevel=0.004, rot=(0, 0, -0.35))]
    join(p, "synchro_Pauldron")
    p = [cylinder("Band", col, (0, -0.18, 0), (0, -0.26, 0), 0.057, 0.055, ARMOR, verts=16),
        box("Light", col, (0, -0.22, -0.057), (0.03, 0.05, 0.006), VISOR)]
    join(p, "synchro_Gauntlet")
    p = [box("Knee", col, (0, 0.0, -0.065), (0.09, 0.12, 0.03), ARMOR, bevel=0.012),
        box("KneeStripe", col, (0, -0.05, -0.082), (0.03, 0.08, 0.006), TRIM)]
    join(p, "synchro_KneePad")
    p = [box("Hip", col, (0.075, -0.1, 0.0), (0.02, 0.16, 0.12), TRIM, bevel=0.006)]
    join(p, "synchro_Thigh")


# ---------------------------------------------------------------- female cut
# The female body (Humanoid "female") is narrower in the shoulders and waist,
# wider at the hips, with a bust: every set gets its own sculpted cuirass
# (<set>_ChestF) that follows those lines, and long hair (F_Hair) plus a
# ponytail (F_Ponytail) that comes out of the back of any helmet.
# ---------------------------------------------------------------- Bastion (original design)
def bastion(col):
    """Layered powered plate: a slab-sided helm with a narrow horizontal visor
    bar and a raised brow ridge, a cuirass with a hexagonal reactor and
    stacked rib plates, three-tier pauldrons, heavy gauntlets with knuckle
    guards, armoured greaves and a squared power pack."""
    p = [open_shell("Shell", col, (0, 0.12, 0.0), 0.165, (1.02, 1.05, 1.12), ARMOR, face=True, neck=-0.12, thick=0.02)]
    p.append(box("Face", col, (0, 0.06, -0.15), (0.2, 0.15, 0.05), ARMOR, bevel=0.018))  # the faceplate slab
    p.append(box("Brow", col, (0, 0.16, -0.155), (0.22, 0.035, 0.06), TRIM, bevel=0.01))
    p.append(box("Jaw", col, (0, -0.02, -0.14), (0.16, 0.05, 0.07), ARMOR, bevel=0.015))
    for sx in (-1, 1):
        p.append(box("Cheek", col, (sx * 0.12, 0.05, -0.1), (0.05, 0.12, 0.1), ARMOR, bevel=0.012, rot=(0, sx * 0.35, 0)))
        p.append(box("Vent", col, (sx * 0.05, -0.02, -0.18), (0.035, 0.03, 0.012), DARK, bevel=0.003))
        p.append(box("Crest", col, (sx * 0.03, 0.29, 0.02), (0.015, 0.025, 0.2), TRIM, bevel=0.004))
    join(p, "bastion_Helmet")
    v = box("Visor", col, (0, 0.105, -0.177), (0.17, 0.028, 0.012), VISOR, bevel=0.004)
    join([v], "bastion_Visor")
    p = [sphere("Plate", col, (0, 0.4, -0.05), 0.23, ARMOR, scale=(1.12, 0.7, 0.72), segs=20),
        box("Back", col, (0, 0.38, 0.13), (0.4, 0.36, 0.08), ARMOR, bevel=0.025),
        cylinder("Collar", col, (0, 0.55, 0.0), (0, 0.68, 0.0), 0.18, 0.16, ARMOR, verts=8),
        cylinder("Reactor", col, (0, 0.42, -0.2), (0, 0.42, -0.23), 0.055, 0.05, TRIM, verts=6),
        cylinder("Core", col, (0, 0.42, -0.229), (0, 0.42, -0.236), 0.038, 0.038, VISOR, verts=6)]
    for k in range(3):
        p.append(box("Rib", col, (0, 0.24 - k * 0.055, -0.15 + k * 0.005), (0.3 - k * 0.03, 0.045, 0.05), ARMOR, bevel=0.012))
    p.append(box("Belt", col, (0, 0.04, -0.02), (0.36, 0.06, 0.28), DARK, bevel=0.012))
    join(p, "bastion_Chest")
    p = []
    for k in range(3):  # three stacked tiers
        p.append(sphere("Tier", col, (0.05, 0.02 - k * 0.055, 0), 0.13 - k * 0.012, ARMOR, scale=(1.2, 0.55, 1.2), segs=16))
    p.append(box("Edge", col, (0.16, 0.0, 0), (0.025, 0.08, 0.22), TRIM, bevel=0.006))
    join(p, "bastion_Pauldron")
    p = [cylinder("Fore", col, (0, -0.03, 0), (0, -0.27, 0), 0.075, 0.07, ARMOR, verts=8),
        box("Guard", col, (0, -0.15, -0.07), (0.07, 0.16, 0.03), TRIM, bevel=0.008),
        box("Knuckle", col, (0, -0.3, -0.04), (0.08, 0.03, 0.05), ARMOR, bevel=0.008)]
    join(p, "bastion_Gauntlet")
    p = [box("Cap", col, (0, 0.0, -0.07), (0.12, 0.1, 0.06), ARMOR, bevel=0.02),
        box("Greave", col, (0, -0.22, -0.07), (0.13, 0.32, 0.07), ARMOR, bevel=0.022),
        box("Ridge", col, (0, -0.22, -0.11), (0.03, 0.28, 0.02), TRIM, bevel=0.005)]
    join(p, "bastion_KneePad")
    p = [box("Plate", col, (0, -0.18, -0.085), (0.15, 0.28, 0.05), ARMOR, bevel=0.02),
        box("Side", col, (0.085, -0.17, 0.0), (0.035, 0.26, 0.14), ARMOR, bevel=0.012)]
    join(p, "bastion_Thigh")
    p = [box("Pack", col, (0, 0.36, 0.22), (0.34, 0.4, 0.14), ARMOR, bevel=0.02),
        box("Cell", col, (0, 0.36, 0.3), (0.22, 0.26, 0.04), DARK, bevel=0.008)]
    for sx in (-1, 1):
        p.append(cylinder("Exhaust", col, (sx * 0.12, 0.18, 0.24), (sx * 0.12, 0.1, 0.26), 0.035, 0.045, DARK, verts=8))
        p.append(box("Strip", col, (sx * 0.06, 0.36, 0.321), (0.015, 0.2, 0.004), VISOR, bevel=0.0))
    join(p, "bastion_Pack")


# ---------------------------------------------------------------- Atlas Frame (original design)
def atlas(col):
    """A mech exoskeleton over a pilot suit: a roll-cage helm with two round
    optics, an open chest frame round a glowing power cell, pistons along the
    arms and legs, and a tall power spine on the back."""
    p = [open_shell("Shell", col, (0, 0.12, 0.01), 0.155, (1.0, 1.0, 1.1), DARK, face=True, neck=-0.11, thick=0.012)]
    for k in range(3):  # the cage bars over the skull
        a = -0.6 + k * 0.6
        p.append(box("Bar", col, (math.sin(a) * 0.12, 0.25 - abs(a) * 0.05, 0.0), (0.025, 0.025, 0.32), ARMOR, bevel=0.006, rot=(0, 0, -a)))
    p.append(box("Halo", col, (0, 0.12, 0.0), (0.36, 0.03, 0.34), ARMOR, bevel=0.01))
    p.append(box("Mandible", col, (0, -0.01, -0.15), (0.14, 0.06, 0.06), ARMOR, bevel=0.012))
    for sx in (-1, 1):
        p.append(cylinder("Optic", col, (sx * 0.05, 0.1, -0.15), (sx * 0.05, 0.1, -0.19), 0.03, 0.026, TRIM, verts=16))
        p.append(box("Antenna", col, (sx * 0.17, 0.2, 0.06), (0.01, 0.12, 0.01), TRIM, bevel=0.002, rot=(0.3, 0, sx * 0.2)))
    join(p, "atlas_Helmet")
    p = []
    for sx in (-1, 1):
        p.append(cylinder("Lens", col, (sx * 0.05, 0.1, -0.189), (sx * 0.05, 0.1, -0.193), 0.021, 0.021, VISOR, verts=16))
    join(p, "atlas_Visor")
    p = [box("Yoke", col, (0, 0.56, -0.02), (0.46, 0.08, 0.3), ARMOR, bevel=0.02),
        box("Cell", col, (0, 0.38, -0.16), (0.11, 0.16, 0.06), VISOR, bevel=0.01),
        box("CellCage", col, (0, 0.38, -0.18), (0.15, 0.2, 0.03), ARMOR, bevel=0.008),
        box("Spine", col, (0, 0.3, 0.14), (0.12, 0.5, 0.08), ARMOR, bevel=0.015),
        box("Hips", col, (0, 0.04, 0.0), (0.38, 0.08, 0.26), ARMOR, bevel=0.015)]
    for sx in (-1, 1):
        p.append(box("Strut", col, (sx * 0.15, 0.3, -0.14), (0.035, 0.5, 0.035), ARMOR, bevel=0.006, rot=(0, 0, sx * 0.08)))
        p.append(cylinder("Piston", col, (sx * 0.2, 0.52, 0.06), (sx * 0.14, 0.08, 0.08), 0.018, 0.018, TRIM, verts=10))
    join(p, "atlas_Chest")
    p = [box("Cowl", col, (0.06, 0.02, 0), (0.2, 0.08, 0.24), ARMOR, bevel=0.02),
        cylinder("Joint", col, (0.0, 0.0, -0.08), (0.0, 0.0, 0.08), 0.05, 0.05, DARK, verts=14),
        box("Lamp", col, (0.15, 0.02, -0.08), (0.03, 0.025, 0.02), VISOR, bevel=0.003)]
    join(p, "atlas_Pauldron")
    p = [cylinder("Piston", col, (0.06, -0.02, 0), (0.06, -0.26, 0), 0.018, 0.016, TRIM, verts=10),
        cylinder("Sleeve", col, (0.06, -0.02, 0), (0.06, -0.12, 0), 0.026, 0.026, ARMOR, verts=10),
        box("Cuff", col, (0, -0.26, 0), (0.1, 0.06, 0.1), ARMOR, bevel=0.012),
        box("Plate", col, (0, -0.14, -0.06), (0.07, 0.18, 0.02), ARMOR, bevel=0.006)]
    join(p, "atlas_Gauntlet")
    p = [cylinder("Knee", col, (-0.07, 0.0, 0), (0.07, 0.0, 0), 0.055, 0.055, DARK, verts=14),
        cylinder("Piston", col, (0.07, -0.02, 0.02), (0.07, -0.36, 0.02), 0.02, 0.018, TRIM, verts=10),
        box("Shin", col, (0, -0.22, -0.065), (0.11, 0.3, 0.04), ARMOR, bevel=0.012),
        box("Foot", col, (0, -0.42, -0.04), (0.13, 0.05, 0.2), ARMOR, bevel=0.012)]
    join(p, "atlas_KneePad")
    p = [box("Frame", col, (0.08, -0.18, 0.0), (0.03, 0.3, 0.06), ARMOR, bevel=0.008),
        cylinder("Piston", col, (0.09, -0.02, 0.04), (0.09, -0.32, 0.04), 0.02, 0.018, TRIM, verts=10)]
    join(p, "atlas_Thigh")
    p = [box("Reactor", col, (0, 0.38, 0.22), (0.26, 0.42, 0.12), ARMOR, bevel=0.02)]
    for k in range(4):
        p.append(box("Fin", col, (0, 0.24 + k * 0.08, 0.29), (0.3, 0.015, 0.05), DARK, bevel=0.003))
    p.append(cylinder("Glow", col, (0, 0.62, 0.22), (0, 0.66, 0.22), 0.05, 0.05, VISOR, verts=14))
    join(p, "atlas_Pack")


def bust(col, mat, z=-0.105, y=0.39, r=0.072):
    return [sphere("Bust", col, (sx * 0.068, y, z), r, mat, scale=(1.0, 0.92, 0.88), segs=18) for sx in (-1, 1)]


# Female torso in spine space (humanoid.gd's lathe): [y, rx, rz].
F_PROFILE = [(-0.06, 0.17, 0.12), (0.0, 0.14, 0.1), (0.04, 0.128, 0.093), (0.12, 0.122, 0.09), (0.26, 0.15, 0.105),
    (0.4, 0.17, 0.115), (0.5, 0.175, 0.105), (0.57, 0.14, 0.085), (0.62, 0.075, 0.058)]


def _prof(y):
    for (y0, a0, b0), (y1, a1, b1) in zip(F_PROFILE, F_PROFILE[1:]):
        if y <= y1:
            t = max(0.0, min(1.0, (y - y0) / (y1 - y0)))
            t = t * t * (3 - 2 * t)
            return a0 + (a1 - a0) * t, b0 + (b1 - b0) * t
    return F_PROFILE[-1][1], F_PROFILE[-1][2]


def _g(dx, dy, sx, sy):
    return math.exp(-(dx * dx) / (2 * sx * sx) - (dy * dy) / (2 * sy * sy))


def fem_point(y, th, lift, bust_k=1.0, keel=0.0):
    """Surface of the female torso (plus lift) at height y, angle th (0 = front)."""
    rx, rz = _prof(y)
    rx += lift
    rz += lift
    if y < 0.3:  # hug the waist tighter than the body lathe: hourglass
        k = 1.0 - 0.06 * math.exp(-((y - 0.14) ** 2) / (2 * 0.06 ** 2))
        rx *= k
    x = math.sin(th) * rx
    z = -math.cos(th) * rz
    # Sculpted bust: two moulded cups with a soft ridge between them.
    if z < 0:
        b = 0.0
        for sx in (-1, 1):
            # Rounder below than above, like a moulded cup.
            sy = 0.036 if y < 0.385 else 0.05
            b += _g(x - sx * 0.068, y - 0.385, 0.04, sy)
        z -= 0.043 * bust_k * min(b, 1.1)
        # Tuck under the bust and a cinched waist plane in front.
        z += 0.006 * bust_k * _g(x, y - 0.315, 0.09, 0.015)
        z -= keel * _g(x, 0, 0.008, 1) * (1 if 0.1 < y < 0.5 else 0)
    return (x, y, z)


def shell(name, col, y0, y1, lift, mat, th0=-math.pi, th1=math.pi, bust_k=1.0, keel=0.0, rings=20, seg=40):
    """A smooth armour shell over the female torso between heights y0..y1
    and angles th0..th1 (a full wrap when the range is 2 pi), thickened."""
    bm = bmesh.new()
    full = abs((th1 - th0) - math.tau) < 1e-4
    cols = seg if full else seg + 1
    grid = []
    for r in range(rings + 1):
        y = y0 + (y1 - y0) * r / rings
        row = []
        for c in range(cols):
            th = th0 + (th1 - th0) * c / seg
            row.append(bm.verts.new(G(*fem_point(y, th, lift, bust_k, keel))))
        grid.append(row)
    for r in range(rings):
        for c in range(seg):
            a, b = grid[r][c], grid[r][(c + 1) % cols]
            cc, d = grid[r + 1][(c + 1) % cols], grid[r + 1][c]
            bm.faces.new((a, d, cc, b))
    ob = mesh_object(name, bm, col, mat, smooth=True)
    m = ob.modifiers.new("t", "SOLIDIFY")
    m.thickness = 0.008
    m.offset = 1
    b = ob.modifiers.new("b", "BEVEL")
    b.width = 0.002
    b.segments = 2
    b.limit_method = "ANGLE"
    return ob


def contour(name, col, pts_fn, n, r, mat):
    """A thin raised line along the torso surface (glowing seams, trims)."""
    pts = [pts_fn(k / (n - 1)) for k in range(n)]
    out = []
    for a, b in zip(pts, pts[1:]):
        out.append(cylinder(name, col, a, b, r, r, mat, verts=6))
    return out


def faulds(col, mat, lift=0.02, n=2, flare=0.35):
    """Flared hip plates hanging from the waist, Warframe style."""
    out = []
    for sx in (-1, 1):
        for k in range(n):
            th = sx * (1.15 + k * 0.55)
            p0 = fem_point(0.03, th, lift)
            out.append(shell("Fauld", col, -0.07 + k * 0.015, 0.06, lift + 0.004 + k * 0.004, mat, th - 0.28, th + 0.28, rings=6, seg=8))
            # The flare: pull the lower edge outward.
            ob = out[-1]
            for v in ob.data.vertices:
                gy = v.co.z
                if gy < 0.03:
                    v.co.x *= 1.0 + (0.03 - gy) * flare * 2.0
                    v.co.y *= 1.0 + (0.03 - gy) * flare * 1.0
    return out


def underline(col, mat, lift, r=0.0035):
    """Glowing line tracing under the bust and up to the collar."""
    out = []
    for sx in (-1, 1):
        f = lambda t, sx=sx: fem_point(0.335 + 0.03 * math.sin(t * math.pi), sx * (0.05 + t * 0.9), lift + 0.003, 1.0)
        out += contour("Under", col, f, 10, r, mat)
        g = lambda t, sx=sx: fem_point(0.36 + t * 0.2, sx * (0.95 - t * 0.55), lift + 0.003, 1.0)
        out += contour("Rise", col, g, 8, r, mat)
    return out


def abs_bands(col, mat, lift, n=3):
    """Overlapping segmented plates around the cinched waist."""
    return [shell("Band", col, 0.07 + k * 0.055, 0.115 + k * 0.055, lift + 0.003 * (n - k), mat, -1.6, 1.6, bust_k=0, rings=4, seg=24) for k in range(n)]


def high_collar(col, mat, h=0.08, fins=True, fin_mat=None):
    out = [cylinder("Collar", col, (0, 0.545, 0.0), (0, 0.545 + h, 0.01), 0.1, 0.07, mat, verts=24)]
    if fins:
        for sx in (-1, 1):
            out.append(box("Fin", col, (sx * 0.085, 0.6, 0.03), (0.012, 0.09, 0.07), fin_mat or mat, bevel=0.004, rot=(0.3, 0, sx * -0.35)))
    return out


def female(col):
    L = 0.012  # armour sits this far off the body
    # Ranger: colony security plate, sculpted to the figure, a segmented
    # waist, hip plates and a pack strap; a cyan status line under the bust.
    p = [shell("Cuirass", col, 0.12, 0.58, L, ARMOR, bust_k=1.0, keel=0.003)]
    p += abs_bands(col, DARK, L) + faulds(col, ARMOR, L + 0.01)
    p += [shell("Back", col, 0.18, 0.56, L + 0.01, ARMOR, math.pi - 1.0, math.pi + 1.0, bust_k=0, rings=10, seg=16)]
    p += high_collar(col, DARK, 0.06, fins=False) + underline(col, VISOR, L + 0.008)
    join(p, "ranger_ChestF")
    # Wolfplate: blackened iron moulded to the body, a keel, thorned fins.
    p = [shell("Cuirass", col, 0.13, 0.58, L + 0.004, ARMOR, bust_k=1.05, keel=0.006)]
    p += abs_bands(col, ARMOR, L + 0.004, 4) + faulds(col, DARK, L + 0.014, 3, 0.45)
    p += [shell("Back", col, 0.16, 0.57, L + 0.014, ARMOR, math.pi - 1.1, math.pi + 1.1, bust_k=0, rings=10, seg=16)]
    p += high_collar(col, DARK, 0.09, fin_mat=TRIM)
    for sx in (-1, 1):
        p.append(cone("Thorn", col, (sx * 0.1, 0.6, -0.04), (sx * 0.17, 0.7, -0.05), 0.014, DARK, verts=6))
    p += underline(col, TRIM, L + 0.012, 0.004)
    join(p, "wolf_ChestF")
    # Vanguard: smooth powered plate, the most sculpted, a tall flared
    # collar and glowing contour seams.
    p = [shell("Cuirass", col, 0.2, 0.585, L + 0.006, ARMOR, bust_k=1.1, keel=0.004)]
    p += abs_bands(col, DARK, L + 0.006) + faulds(col, ARMOR, L + 0.016, 2, 0.5)
    p += [shell("Back", col, 0.15, 0.58, L + 0.016, ARMOR, math.pi - 1.2, math.pi + 1.2, bust_k=0, rings=10, seg=16)]
    p += high_collar(col, ARMOR, 0.1, fin_mat=TRIM) + underline(col, VISOR, L + 0.014)
    join(p, "vanguard_ChestF")
    # Shade: the suit is the paint; glowing seams trace the figure, a collar,
    # nodes and a thin belt, Gantz style.
    p = [cylinder("Collar", col, (0, 0.54, 0), (0, 0.63, 0), 0.1, 0.09, DARK, verts=20)]
    p += node("ChestNode", col, fem_point(0.47, 0.0, 0.004), (0, 0.2, -1), 0.02)
    for sx in (-1, 1):
        p += node("CollarNode", col, (sx * 0.075, 0.59, -0.075), (sx * 0.6, 0, -1), 0.015)
        p += contour("Seam", col, lambda t, sx=sx: fem_point(0.05 + t * 0.28, sx * (0.75 - t * 0.35), 0.003, 1.0), 10, 0.003, DARK)
    p += underline(col, DARK, 0.002, 0.003)
    p += [cylinder("Belt", col, (0, 0.04, 0), (0, 0.07, 0), 0.133, 0.13, DARK, verts=24)]
    join(p, "shade_ChestF")
    # Synchro: a glossy moulded plate over the bust, the core between, a bare
    # cinched waist with hip panels.
    p = [shell("Plate", col, 0.3, 0.57, L - 0.004, ARMOR, -1.5, 1.5, bust_k=1.0, rings=14, seg=28)]
    p += [cylinder("Core", col, fem_point(0.38, 0, 0.012), Vector(fem_point(0.38, 0, 0.012)) + Vector((0, 0, -0.012)), 0.024, 0.02, VISOR, verts=20),
        cylinder("CoreRim", col, fem_point(0.38, 0, 0.008), Vector(fem_point(0.38, 0, 0.008)) + Vector((0, 0, -0.01)), 0.036, 0.034, DARK, verts=20)]
    p += faulds(col, TRIM, 0.008, 1, 0.3) + high_collar(col, ARMOR, 0.06, fins=False)
    for sx in (-1, 1):
        p.append(box("Stripe", col, (sx * 0.11, 0.2, -0.105), (0.022, 0.14, 0.012), TRIM, bevel=0.004, rot=(0, 0, sx * 0.25)))
    join(p, "synchro_ChestF")
    hairstyles(col)



# ---------------------------------------------------------------- hairstyles
# Head pivot space: skull centre (0, 0.1, 0), face toward -z, skull radius
# ~0.115. Every style stays above the collar line (y > -0.02) so it never
# pokes through chest or back armour. Material "Hair" takes the hair colour.
def cap(col, y=0.135, sy=0.86, r=0.124):
    return sphere("Cap", col, (0, y, 0.012), r, HAIR, scale=(0.96, sy, 1.04), segs=24)


def hairstyles(col):
    # Female long: shoulder-length, swept fringe, locks framing the face.
    p = [cap(col), sphere("Fringe", col, (0.03, 0.19, -0.085), 0.06, HAIR, scale=(1.5, 0.45, 0.6), segs=16)]
    for y, w, d, z in ((0.08, 0.115, 0.075, 0.055), (0.02, 0.11, 0.065, 0.068), (-0.0, 0.1, 0.055, 0.072)):
        p.append(sphere("Fall", col, (0, y, z), 1.0, HAIR, scale=(w, 0.1, d), segs=18))
    for sx in (-1, 1):
        p.append(sphere("Lock", col, (sx * 0.1, 0.05, -0.02), 1.0, HAIR, scale=(0.028, 0.085, 0.05), segs=12))
    join(p, "F_Hair")
    # Female bob: chin length, straight fringe.
    p = [cap(col, r=0.128), box("Fringe", col, (0, 0.19, -0.1), (0.19, 0.05, 0.05), HAIR, bevel=0.02)]
    p.append(sphere("Bob", col, (0, 0.08, 0.02), 1.0, HAIR, scale=(0.135, 0.09, 0.125), segs=20))
    join(p, "F_Bob")
    # Female high ponytail.
    p = [cap(col, r=0.122), cylinder("Tie", col, (0, 0.22, 0.09), (0, 0.24, 0.11), 0.026, 0.026, DARK, verts=12)]
    a = Vector((0, 0.235, 0.105))
    for d, r0, r1 in (((0, 0.02, 0.05), 0.03, 0.036), ((0, -0.07, 0.04), 0.036, 0.03), ((0, -0.1, 0.01), 0.03, 0.018), ((0, -0.07, -0.015), 0.018, 0.005)):
        b = a + Vector(d)
        p.append(cylinder("Tail", col, tuple(a), tuple(b), r0, r1, HAIR, verts=12))
        a = b
    join(p, "F_Ponytail")
    # Male crop: short, tight to the skull, a hard hairline.
    p = [sphere("Crop", col, (0, 0.14, 0.012), 0.121, HAIR, scale=(0.95, 0.8, 1.03), segs=24)]
    join(p, "M_Crop")
    # Male mohawk: shaved sides, a tall crest front to back.
    p = [sphere("Shave", col, (0, 0.135, 0.012), 0.118, DARK, scale=(0.95, 0.8, 1.02), segs=20)]
    for k in range(6):
        z = -0.09 + k * 0.04
        h = 0.07 - abs(k - 2) * 0.012
        p.append(cone("Spike", col, (0, 0.2 - abs(z) * 0.3, z), (0, 0.2 - abs(z) * 0.3 + h, z + 0.02), 0.03, HAIR, verts=8))
    join(p, "M_Mohawk")
    # Male slick-back: volume on top swept back.
    p = [cap(col, y=0.14, sy=0.9, r=0.125), sphere("Quiff", col, (0, 0.215, -0.04), 0.07, HAIR, scale=(1.3, 0.55, 1.4), segs=16)]
    join(p, "M_Slick")
    # Beard: jaw, chin and moustache.
    p = [sphere("Jaw", col, (0, 0.02, -0.05), 0.08, HAIR, scale=(1.18, 0.75, 0.95), segs=18),
        box("Stache", col, (0, 0.065, -0.11), (0.06, 0.014, 0.02), HAIR, bevel=0.006)]
    join(p, "M_Beard")


col = fresh_collection("ArmorSets")
wolf(col)
vanguard(col)
bastion(col)
atlas(col)
shade(col)
synchro(col)
female(col)
if os.environ.get("HARROW_EXPORT", "1") == "1":
    export_glb(col, "armor_sets.glb")
col.hide_viewport = False
bpy.context.view_layer.layer_collection.children[col.name].exclude = False
for i, ob in enumerate(o for o in col.objects if not o.hide_render):
    ob.location = ((i % 9) * 0.5 - 2.0, 70.0 + (i // 9) * 0.6, 1.2)
print("armor sets done", len(col.objects))
