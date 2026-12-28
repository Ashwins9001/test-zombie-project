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
def bust(col, mat, z=-0.105, y=0.39, r=0.072):
    return [sphere("Bust", col, (sx * 0.068, y, z), r, mat, scale=(1.0, 0.92, 0.88), segs=18) for sx in (-1, 1)]


def female(col):
    # Ranger: segmented colony-security plate, belted at a narrow waist.
    p = [sphere("Plate", col, (0, 0.42, -0.04), 0.17, ARMOR, scale=(1.0, 0.62, 0.62), segs=20)] + bust(col, ARMOR)
    p += [cylinder("Waist", col, (0, 0.12, 0), (0, 0.25, 0), 0.135, 0.15, DARK, verts=20),
        box("Back", col, (0, 0.34, 0.11), (0.3, 0.36, 0.06), ARMOR, bevel=0.015),
        cylinder("Collar", col, (0, 0.53, 0), (0, 0.6, 0), 0.115, 0.1, DARK, verts=18),
        box("Light", col, (0.08, 0.47, -0.135), (0.04, 0.012, 0.012), VISOR)]
    join(p, "ranger_ChestF")
    # Wolfplate: a blackened cuirass with a keel down the centre and a
    # thorned gorget, its bust moulded in iron.
    p = [sphere("Plate", col, (0, 0.41, -0.035), 0.175, ARMOR, scale=(1.0, 0.66, 0.64), segs=20)] + bust(col, ARMOR, r=0.075)
    p += [box("Keel", col, (0, 0.27, -0.155), (0.03, 0.3, 0.03), TRIM, bevel=0.006),
        cylinder("Waist", col, (0, 0.1, 0), (0, 0.24, 0), 0.13, 0.15, ARMOR, verts=20),
        cylinder("Gorget", col, (0, 0.53, 0), (0, 0.64, 0), 0.13, 0.105, DARK, verts=18),
        box("Back", col, (0, 0.33, 0.115), (0.32, 0.4, 0.07), ARMOR, bevel=0.015)]
    for sx in (-1, 1):
        p.append(cone("Thorn", col, (sx * 0.1, 0.6, -0.04), (sx * 0.16, 0.68, -0.06), 0.015, DARK, verts=6))
    join(p, "wolf_ChestF")
    # Vanguard: smooth powered plate, sculpted, with a tall collar.
    p = [sphere("Pec", col, (0, 0.41, -0.03), 0.18, ARMOR, scale=(1.05, 0.62, 0.66), segs=20)] + bust(col, ARMOR, r=0.078)
    p += [box("Abs", col, (0, 0.17, -0.1), (0.22, 0.14, 0.06), DARK, bevel=0.02),
        cylinder("Waist", col, (0, 0.1, 0), (0, 0.22, 0), 0.13, 0.14, ARMOR, verts=20),
        cylinder("Collar", col, (0, 0.54, 0), (0, 0.64, 0), 0.14, 0.12, ARMOR, verts=20),
        box("Stripe", col, (0.09, 0.47, -0.19), (0.06, 0.016, 0.016), TRIM, bevel=0.004)]
    join(p, "vanguard_ChestF")
    # Shade: the suit is the paint; a collar, seams and nodes that trace the shape.
    p = [cylinder("Collar", col, (0, 0.54, 0), (0, 0.63, 0), 0.105, 0.095, DARK, verts=20)]
    p += node("ChestNode", col, (0, 0.33, -0.13), (0, 0.1, -1), 0.022)
    for sx in (-1, 1):
        p += node("CollarNode", col, (sx * 0.075, 0.59, -0.075), (sx * 0.6, 0, -1), 0.015)
        p.append(box("Seam", col, (sx * 0.12, 0.22, -0.1), (0.012, 0.22, 0.01), DARK, rot=(0, 0, sx * -0.3)))
    p += [cylinder("Belt", col, (0, 0.08, 0), (0, 0.12, 0), 0.14, 0.14, DARK, verts=20)]
    join(p, "shade_ChestF")
    # Synchro: a glossy moulded chest plate with the core between.
    p = [sphere("Plate", col, (0, 0.43, -0.05), 0.16, ARMOR, scale=(1.0, 0.5, 0.6), segs=20)] + bust(col, ARMOR, r=0.07)
    p += [cylinder("Core", col, (0, 0.33, -0.15), (0, 0.33, -0.165), 0.028, 0.024, VISOR, verts=20),
        cylinder("CoreRim", col, (0, 0.33, -0.14), (0, 0.33, -0.153), 0.04, 0.038, DARK, verts=20),
        box("Waist", col, (0, 0.13, -0.1), (0.22, 0.045, 0.04), TRIM, bevel=0.01),
        cylinder("Collar", col, (0, 0.54, 0), (0, 0.61, 0), 0.1, 0.09, ARMOR, verts=18)]
    for sx in (-1, 1):
        p.append(box("Stripe", col, (sx * 0.11, 0.22, -0.11), (0.025, 0.16, 0.015), TRIM, bevel=0.004, rot=(0, 0, sx * 0.25)))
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
