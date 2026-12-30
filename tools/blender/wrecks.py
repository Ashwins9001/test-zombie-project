"""Wrecked cars -> assets/models/wrecks.glb

Wreck_0 (burnt sedan), Wreck_1 (rusted pickup), Wreck_2 (faded teal sedan).
Origin on the ground under the middle, nose toward -Z (Godot), ~4.5-5.2 m long.
props.gd::wreck places them with a 1.95 x 1.5 x 4.7 box collider.

Unlike the first wrecks (whose tyres hid inside the body flanks, so in play
they looked wheel-less), the body here stops above the wheels: each corner
has a cut wheel arch with a lip, and the tyre sits flush with the flank, so
all four wheels read from a standing eye, the truck bed and the cab.

Run: blender --background --python tools/blender/wrecks.py
     (or exec it live through the MCP add-on). HARROW_EXPORT=0 skips export.
All geometry is generated here, so it's free to use.
"""
import bpy, bmesh, math, os, random
from mathutils import Vector
exec(open(os.path.join(os.environ.get("HARROW_PROJECT", r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project"), "tools", "blender", "common.py")).read())

rnd = random.Random(11)

BURNT = material("Burnt", (0.06, 0.05, 0.045), 0.95, 0.3)
RUST = material("RustPaint", (0.38, 0.18, 0.1), 0.85, 0.4)
TEAL = material("FadedTeal", (0.2, 0.36, 0.36), 0.7, 0.3)
GLASS = material("BrokenGlass", (0.05, 0.07, 0.08), 0.15, 0.2)
TIRE = material("TireW", (0.035, 0.035, 0.035), 0.92)
METAL = material("BareMetal", (0.3, 0.29, 0.28), 0.5, 0.8)
RUSTED = material("Corrosion", (0.24, 0.11, 0.05), 0.95, 0.2)
DARK = material("Undercarriage", (0.02, 0.02, 0.02), 0.95)
LAMP = material("DeadLamp", (0.55, 0.52, 0.45), 0.25, 0.3)


def displace(ob, strength, size):
    tex = bpy.data.textures.new(ob.name + "_n", "CLOUDS")
    tex.noise_scale = size
    tex.noise_depth = 2
    mod = ob.modifiers.new("Disp", "DISPLACE")
    mod.texture = tex
    mod.strength = strength
    mod.texture_coords = "LOCAL"


def arch_cut(body, col, x_side, z, r, hw, depth=0.45):
    """Cut a wheel-arch pocket into one flank (not a tunnel through the car)."""
    x0 = x_side * (hw - depth)
    x1 = x_side * (hw + 0.3)
    c = cylinder("ArchCut", col, (x0, r * 0.95, z), (x1, r * 0.95, z), r + 0.1, r + 0.1, verts=24)
    boolean(body, c)
    return c


def arc(name, col, x0, x1, cy, z, r_in, r_out, mat, a0=-0.15, a1=math.pi + 0.15, segs=16):
    """A half-ring in the YZ plane between x0 and x1 (Godot coords): the arch
    lip over a wheel (a0..a1 measured from +Z toward +Y, so 0..pi is the top)."""
    bm = bmesh.new()
    rings = []
    for x in (x0, x1):
        outer, inner = [], []
        for i in range(segs + 1):
            a = a0 + (a1 - a0) * i / segs
            outer.append(bm.verts.new(G(x, cy + math.sin(a) * r_out, z + math.cos(a) * r_out)))
            inner.append(bm.verts.new(G(x, cy + math.sin(a) * r_in, z + math.cos(a) * r_in)))
        rings.append((outer, inner))
    (o0, i0), (o1, i1) = rings
    for i in range(segs):
        bm.faces.new((o0[i], o0[i + 1], o1[i + 1], o1[i])) # outer skin
        bm.faces.new((i0[i + 1], i0[i], i1[i], i1[i + 1])) # inner skin
        bm.faces.new((o1[i], o1[i + 1], i1[i + 1], i1[i])) # outboard face
        bm.faces.new((i0[i], i0[i + 1], o0[i + 1], o0[i])) # inboard face
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return mesh_object(name, bm, col, mat)


def half_disc(name, col, x, cy, z, r, mat, segs=16):
    """The dark arch liner behind a tyre: a half disc, flat side down."""
    bm = bmesh.new()
    c = bm.verts.new(G(x, cy, z))
    vs = [bm.verts.new(G(x, cy + math.sin(math.pi * i / segs) * r, z + math.cos(math.pi * i / segs) * r)) for i in range(segs + 1)]
    for i in range(segs):
        bm.faces.new((c, vs[i], vs[i + 1]))
    bm2 = bm
    for f in bm2.faces:
        f.smooth = False
    ob = mesh_object(name, bm, col, mat)
    return ob


def wheel(parts, col, x_side, z, r, hw, flat, burnt):
    """A tyre flush with the flank, its rim and hub, and a brake disc behind."""
    w = 0.26
    x_out = x_side * (hw + 0.01)
    x_in = x_side * (hw - w)
    cy = r if not flat else r * 0.82
    t = cylinder("Tire", col, (x_in, cy, z), (x_out, cy, z), r, r, TIRE, verts=20)
    if flat: # squashed: the bottom flattens on the ground, the sidewall bulges
        t.scale = (1.0, 0.82, 1.0) # local Y is world up (cylinder() tracks Z along the axle, Y up)
        t.location.z = cy * 0.97
    parts.append(t)
    # Sidewall bulge ring + tread lip so the silhouette reads as a tyre.
    parts.append(cylinder("Sidewall", col, (x_out - x_side * 0.015, cy, z), (x_out + x_side * 0.01, cy, z), r * 0.92, r * 0.92, TIRE, verts=20))
    rim_mat = DARK if burnt else METAL
    parts.append(cylinder("Rim", col, (x_out, cy, z), (x_out + x_side * 0.02, cy, z), r * 0.6, r * 0.6, rim_mat, verts=16))
    parts.append(cylinder("Dish", col, (x_out - x_side * 0.01, cy, z), (x_out + x_side * 0.005, cy, z), r * 0.52, r * 0.4, DARK, verts=16))
    parts.append(cylinder("Hub", col, (x_out + x_side * 0.02, cy, z), (x_out + x_side * 0.05, cy, z), r * 0.16, r * 0.12, rim_mat, verts=10))
    for k in range(5): # lug nuts
        a = k / 5 * math.tau
        ly, lz = math.sin(a) * r * 0.3, math.cos(a) * r * 0.3
        parts.append(cylinder("Lug", col, (x_out + x_side * 0.02, cy + ly, z + lz), (x_out + x_side * 0.04, cy + ly, z + lz), 0.018, 0.018, METAL, verts=6))
    # Arch liner (the dark pocket behind the tyre) and the arch lip.
    ac = r * 0.95
    parts.append(half_disc("Liner", col, x_side * (hw - 0.42), ac, z, r + 0.1, DARK))
    parts.append(arc("LinerRoof", col, x_side * (hw - 0.42), x_side * (hw - 0.02), ac, z, r + 0.09, r + 0.1, DARK))
    parts.append(arc("Lip", col, x_side * (hw - 0.03), x_side * (hw + 0.035), ac, z, r + 0.095, r + 0.15, RUSTED))


def sedan(col, paint, name, burnt, flats, seed):
    L, W = 4.5, 1.86
    hw = W / 2
    parts = []
    r = 0.33
    zs = (-L / 2 + 0.92, L / 2 - 0.88)
    # Lower body: sills at 0.36 (above the tyre centre line), a rounded tub.
    body = loft("Body", col, [
        (-L / 2, hw - 0.12, 0.38, 0.78),
        (-L / 2 + 0.25, hw - 0.02, 0.33, 0.9),
        (-L / 2 + 1.3, hw, 0.32, 0.94),
        (L / 2 - 1.2, hw, 0.32, 0.95),
        (L / 2 - 0.22, hw - 0.02, 0.34, 0.92),
        (L / 2, hw - 0.12, 0.42, 0.86),
    ], paint, ring=20, power=4.2)
    displace(body, 0.07, 0.7)
    cutters = []
    for z in zs:
        for xs in (-1, 1):
            cutters.append(arch_cut(body, col, xs, z, r, hw))
    apply_all(body)
    for c in cutters:
        bpy.data.objects.remove(c, do_unlink=True)
    parts.append(body)
    # Cabin: A/C pillars over a glass band, a roof with a dent.
    cab = loft("Cabin", col, [
        (-0.95, hw - 0.1, 0.9, 0.96), (-0.5, hw - 0.17, 0.9, 1.44),
        (0.75, hw - 0.17, 0.9, 1.45), (1.35, hw - 0.1, 0.9, 0.97)], paint, ring=14, power=5.0)
    displace(cab, 0.05, 0.5)
    parts.append(cab)
    # Glass: the windscreen is crazed, one side window is gone (a dark hole).
    parts.append(box("Screen", col, (0, 1.2, -0.745), (W - 0.44, 0.6, 0.04), GLASS, rot=(0.75, 0, 0)))
    parts.append(box("RearScreen", col, (0, 1.21, 1.075), (W - 0.44, 0.66, 0.04), GLASS, rot=(-0.9, 0, 0)))
    gone = seed % 2
    for xs in (-1, 1):
        mat = DARK if (xs > 0) == bool(gone) else GLASS
        parts.append(box("Side", col, (xs * (hw - 0.155), 1.19, 0.15), (0.03, 0.36, 1.3), mat))
        parts.append(box("BPillar", col, (xs * (hw - 0.145), 1.19, 0.12), (0.04, 0.4, 0.08), paint))
        # Door seams and a handle so the flank isn't a blank tube.
        for dz in (-0.55, 0.62):
            parts.append(box("Seam", col, (xs * (hw + 0.004), 0.66, dz), (0.01, 0.5, 0.015), DARK))
        parts.append(box("Handle", col, (xs * (hw + 0.012), 0.82, -0.25), (0.02, 0.03, 0.16), METAL))
        parts.append(box("Mirror", col, (xs * (hw + 0.08), 1.0, -0.75), (0.14, 0.09, 0.05), paint, rot=(0, xs * 0.3, 0)))
        parts.append(box("Sill", col, (xs * (hw - 0.03), 0.36, 0.0), (0.06, 0.06, 2.0), RUSTED))
    # Nose and tail: bumpers (the front one hangs off on one side), lamps, grille.
    hang = 0.12 if seed % 3 == 0 else 0.0
    parts.append(box("Bumper", col, (0, 0.45 - hang * 0.5, -L / 2 - 0.03), (W - 0.06, 0.16, 0.12), METAL, rot=(0, 0, hang)))
    parts.append(box("RearBumper", col, (0, 0.48, L / 2 + 0.03), (W - 0.06, 0.16, 0.12), METAL))
    parts.append(box("Grille", col, (0, 0.66, -L / 2 + 0.02), (0.9, 0.16, 0.04), DARK))
    for xs in (-1, 1):
        parts.append(box("Head", col, (xs * 0.62, 0.7, -L / 2 + 0.04), (0.34, 0.13, 0.04), LAMP if not burnt else DARK))
        parts.append(box("Tail", col, (xs * 0.64, 0.76, L / 2 + 0.0), (0.3, 0.12, 0.04), DARK))
    parts.append(box("Under", col, (0, 0.24, 0), (W - 0.5, 0.06, L - 1.4), DARK))
    for i, z in enumerate(zs):
        for j, xs in enumerate((-1, 1)):
            wheel(parts, col, xs, z, r, hw, (i * 2 + j) in flats, burnt)
    return join(parts, name)


def pickup(col, paint, name, flats, seed):
    L, W = 5.2, 2.0
    hw = W / 2
    parts = []
    r = 0.37
    zs = (-L / 2 + 0.95, L / 2 - 1.0)
    # Front: bonnet and cab base, ending at the back of the cab.
    body = loft("Front", col, [
        (-L / 2, hw - 0.12, 0.42, 0.86),
        (-L / 2 + 0.25, hw - 0.02, 0.38, 1.0),
        (0.2, hw, 0.36, 1.02),
        (0.25, hw, 0.36, 1.02),
    ], paint, ring=20, power=4.6)
    displace(body, 0.06, 0.7)
    c = arch_cut(body, col, -1, zs[0], r, hw)
    c2 = arch_cut(body, col, 1, zs[0], r, hw)
    apply_all(body)
    for cc in (c, c2):
        bpy.data.objects.remove(cc, do_unlink=True)
    parts.append(body)
    cab = loft("Cabin", col, [
        (-1.6, hw - 0.1, 1.0, 1.05), (-1.25, hw - 0.15, 1.0, 1.66),
        (0.05, hw - 0.15, 1.0, 1.66), (0.22, hw - 0.1, 1.0, 1.1)], paint, ring=14, power=5.0)
    parts.append(cab)
    parts.append(box("Screen", col, (0, 1.36, -1.445), (W - 0.44, 0.64, 0.04), GLASS, rot=(0.52, 0, 0)))
    parts.append(box("BackGlass", col, (0, 1.38, 0.16), (W - 0.5, 0.36, 0.04), GLASS))
    for xs in (-1, 1):
        parts.append(box("Side", col, (xs * (hw - 0.155), 1.35, -0.6), (0.03, 0.4, 1.1), GLASS if xs < 0 else DARK))
        parts.append(box("Seam", col, (xs * (hw + 0.004), 0.72, -0.05), (0.01, 0.55, 0.015), DARK))
        parts.append(box("Mirror", col, (xs * (hw + 0.1), 1.15, -1.3), (0.16, 0.12, 0.05), METAL, rot=(0, xs * 0.3, 0)))
    # The bed: an open box with walls, ribs and a dropped tailgate.
    bed_z0, bed_z1 = 0.3, L / 2
    bl = bed_z1 - bed_z0
    bz = (bed_z0 + bed_z1) / 2
    parts.append(box("BedFloor", col, (0, 0.62, bz), (W - 0.12, 0.06, bl), RUSTED))
    for xs in (-1, 1):
        wall = box("BedWall", col, (xs * (hw - 0.05), 0.82, bz), (0.1, 0.46, bl), paint, bevel=0.015)
        parts.append(wall)
        parts.append(box("BedRail", col, (xs * (hw - 0.05), 1.06, bz), (0.14, 0.04, bl), METAL))
        # The rear arch in the bed wall: an arch-shaped fender.
        # The wheel tub inside the bed, over the rear arch liner.
        parts.append(box("WheelTub", col, (xs * (hw - 0.27), 0.74, zs[1]), (0.36, 0.22, 2.0 * (r + 0.12)), RUSTED, bevel=0.04))
        parts.append(arc("Fender", col, xs * (hw - 0.22), xs * (hw + 0.04), r * 0.95, zs[1], r + 0.1, r + 0.2, paint))
    for k in range(4):
        parts.append(box("Rib", col, (0, 0.655, bed_z0 + 0.3 + k * 0.55), (W - 0.2, 0.02, 0.06), METAL))
    parts.append(box("Tailgate", col, (0, 0.42, L / 2 + 0.04), (W - 0.14, 0.48, 0.06), paint, rot=(0.12, 0, 0))) # dropped open, hanging
    parts.append(box("Chassis", col, (0, 0.38, bz), (1.0, 0.18, bl), DARK))
    # Nose: chrome bumper, grille, lamps.
    parts.append(box("Bumper", col, (0, 0.48, -L / 2 - 0.04), (W, 0.2, 0.14), METAL))
    parts.append(box("Grille", col, (0, 0.72, -L / 2 + 0.03), (1.1, 0.26, 0.04), DARK))
    for xs in (-1, 1):
        parts.append(box("Head", col, (xs * 0.72, 0.76, -L / 2 + 0.05), (0.26, 0.18, 0.04), LAMP))
    parts.append(box("Under", col, (0, 0.26, -1.0), (W - 0.5, 0.06, 2.4), DARK))
    for i, z in enumerate(zs):
        for j, xs in enumerate((-1, 1)):
            wheel(parts, col, xs, z, r, hw, (i * 2 + j) in flats, False)
    return join(parts, name)


def build_wrecks():
    col = fresh_collection("Wrecks")
    obs = [
        sedan(col, BURNT, "Wreck_0", True, {1}, 0),
        pickup(col, RUST, "Wreck_1", {2}, 1),
        sedan(col, TEAL, "Wreck_2", False, {0}, 2),
    ]
    for ob in obs:
        smooth_by_angle(ob, 40)
        make_lods(ob) # a road of wrecks: drawn at 1/2, 1/4, 1/8 the triangles further off
    return col


col = build_wrecks()
if os.environ.get("HARROW_EXPORT", "1") == "1":
    export_glb(col, "wrecks.glb")
print("wrecks done", [o.name for o in col.objects if not o.hide_render])
