"""Rook's armoured carrier -> assets/models/carrier.glb

An all-black futuristic armoured troop carrier for the escort chapter (the
truck in scripts/level/truck.gd). Godot coordinates: origin on the ground
under the middle, nose toward -Z, 7.2 m long, 2.7 m wide. The crew rides in
an enclosed bay behind the cab (floor at 1.0 m, z -1.3 .. 3.3) with a firing
band all round at shoulder height (2.1 .. 2.8 m) and a roof at 3.0 m; the
back is open with a ramp. Collision comes from truck.gd, not this mesh.

Parts: Carrier_Body (hull, cab, bay, armour), Wheel_0 (one wheel,
centred on its axle; truck.gd places six). Materials: Armor (matte black),
Trim (gunmetal), Glow (cyan light strips), Tail (red), Glass, Rubber.
All geometry is generated here, so it's free to use.
"""
import bpy, bmesh, math, os
from mathutils import Vector
exec(open(r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project\tools\blender\common.py").read())

ARMOR = material("Armor", (0.02, 0.022, 0.025), 0.55, 0.35)
TRIM = material("Trim", (0.12, 0.13, 0.14), 0.4, 0.8)
GLOW = material("Glow", (0.2, 0.9, 1.0), 0.2, 0.0, emit=(0.2, 0.9, 1.0), emit_strength=6.0)
TAIL = material("Tail", (0.9, 0.05, 0.03), 0.3, 0.0, emit=(1.0, 0.05, 0.03), emit_strength=4.0)
GLASS = material("Glass", (0.01, 0.015, 0.02), 0.05, 0.6)
RUBBER = material("Rubber", (0.02, 0.02, 0.02), 0.9)

col = fresh_collection("Carrier")
W = 1.35  # half width


def hull(p):
    # Chassis: a low armoured tub with an angled glacis plate at the nose.
    p.append(loft("Tub", col, [(-3.75, W - 0.25, 0.55, 0.85), (-3.45, W - 0.05, 0.45, 1.05), (3.3, W - 0.05, 0.45, 1.05), (3.55, W - 0.25, 0.55, 0.95)], ARMOR, ring=8, power=6.0))
    glacis = box("Glacis", col, (0, 1.35, -3.15), (2.5, 0.08, 1.3), ARMOR, bevel=0.03, rot=(0.62, 0, 0))
    p.append(glacis)
    # Cab: faceted, with a narrow slit windscreen.
    p.append(box("Cab", col, (0, 1.65, -2.35), (2.55, 1.3, 2.1), ARMOR, bevel=0.06))
    p.append(box("CabRoof", col, (0, 2.38, -2.25), (2.35, 0.18, 1.8), ARMOR, bevel=0.05))
    p.append(box("Screen", col, (0, 1.95, -3.39), (2.0, 0.28, 0.06), GLASS, rot=(0.35, 0, 0)))
    for sx in (-1, 1):
        p.append(box("SideSlit", col, (sx * 1.285, 1.95, -2.5), (0.04, 0.22, 1.2), GLASS))
        # Faceted cheek plates.
        p.append(box("Cheek", col, (sx * 1.2, 1.25, -2.9), (0.3, 0.7, 1.2), ARMOR, bevel=0.03, rot=(0, sx * 0.25, sx * 0.12)))
    # Troop bay: lower walls, pillars, roof (the band between is open).
    for sx in (-1, 1):
        p.append(box("BayWall", col, (sx * (W - 0.08), 1.55, 1.0), (0.16, 1.1, 4.6), ARMOR, bevel=0.03))
        p.append(box("Skirt", col, (sx * (W + 0.02), 0.95, 0.2), (0.08, 0.6, 6.4), ARMOR, bevel=0.02, rot=(0, 0, sx * -0.1)))
        for z in (-1.25, 0.25, 1.75, 3.25):
            p.append(box("Pillar", col, (sx * (W - 0.08), 2.45, z), (0.14, 0.75, 0.14), TRIM))
        # Armour panels with bolt rows, and the light strip.
        for k, z in enumerate((-0.6, 0.9, 2.4)):
            p.append(box("Panel", col, (sx * (W + 0.0), 1.5, z), (0.05, 0.75, 1.3), TRIM, bevel=0.01))
        p.append(box("Strip", col, (sx * (W + 0.03), 2.03, 1.0), (0.03, 0.04, 4.4), GLOW))
        p.append(box("SkirtStrip", col, (sx * (W + 0.07), 0.68, 0.2), (0.03, 0.03, 6.0), GLOW))
    p.append(box("BayRoof", col, (0, 3.02, 1.0), (2.75, 0.14, 4.7), ARMOR, bevel=0.03))
    p.append(box("RoofEdge", col, (0, 2.93, 1.0), (2.85, 0.06, 4.8), TRIM))
    # Roof: a sensor mast, a turret ring and a light bar.
    p.append(cylinder("Ring", col, (0, 3.09, 0.6), (0, 3.2, 0.6), 0.55, 0.5, TRIM, verts=24))
    p.append(box("LightBar", col, (0, 2.5, -3.1), (1.6, 0.06, 0.08), GLOW))
    p.append(cylinder("Mast", col, (0.9, 3.09, 2.6), (0.9, 4.2, 2.6), 0.02, 0.01, TRIM, verts=6))
    # Nose: headlight slits and a ram.
    for sx in (-1, 1):
        p.append(box("Head", col, (sx * 0.85, 1.0, -3.72), (0.5, 0.06, 0.05), GLOW))
    p.append(box("Ram", col, (0, 0.75, -3.85), (2.3, 0.35, 0.2), TRIM, bevel=0.04))
    for x in (-0.8, 0, 0.8):
        p.append(box("RamTooth", col, (x, 0.75, -3.98), (0.18, 0.3, 0.2), TRIM, bevel=0.02, rot=(0, 0.785, 0)))
    # Back: tail lights and the ramp hinge.
    for sx in (-1, 1):
        p.append(box("TailL", col, (sx * 1.1, 1.45, 3.5), (0.3, 0.6, 0.05), TAIL))
    p.append(box("Hinge", col, (0, 1.0, 3.45), (1.8, 0.12, 0.15), TRIM))


parts = []
hull(parts)
join(parts, "Carrier_Body")
w = [cylinder("Tire", col, (-0.22, 0, 0), (0.22, 0, 0), 0.56, 0.56, RUBBER, verts=24),
    cylinder("Rim", col, (0.2, 0, 0), (0.24, 0, 0), 0.34, 0.34, TRIM, verts=8),
    cylinder("Hub", col, (0.23, 0, 0), (0.27, 0, 0), 0.1, 0.1, GLOW, verts=12)]
for k in range(10):  # chunky tread blocks
    a = k / 10 * math.tau
    w.append(box("Tread", col, (0, math.sin(a) * 0.56, math.cos(a) * 0.56), (0.42, 0.08, 0.12), RUBBER, rot=(-a, 0, 0)))
join(w, "Wheel_0")
if os.environ.get("HARROW_EXPORT", "1") == "1":
    export_glb(col, "carrier.glb")
print("carrier done", len(col.objects))


# ---------------------------------------------------------------- drop pod + dropship -> pod.glb
# Pod_Body: an upright orbital drop pod, origin on the ground, hatch facing
# -Z (Godot). Pod_Inner: the dark padded interior shell (normals inward) you
# see from inside. Pod_Hatch: the door, blown off in the intro. Dropship_0:
# the burning troop ship (~22 m), nose toward -Z.
pcol = fresh_collection("Pod")
POD = material("PodArmor", (0.18, 0.19, 0.2), 0.45, 0.6)
SCORCH = material("Scorch", (0.03, 0.025, 0.02), 0.9, 0.2)
PAD = material("Pad", (0.04, 0.04, 0.045), 0.9, 0.0)
RED = material("Alarm", (1.0, 0.1, 0.05), 0.3, 0.0, emit=(1.0, 0.1, 0.05), emit_strength=5.0)
p = []
p.append(cylinder("Nozzle", pcol, (0, 0.0, 0), (0, 0.35, 0), 0.35, 0.62, SCORCH, verts=8))
p.append(cylinder("Body", pcol, (0, 0.35, 0), (0, 2.1, 0), 0.8, 0.74, POD, verts=8))
p.append(cylinder("Cap", pcol, (0, 2.1, 0), (0, 2.65, 0), 0.74, 0.32, POD, verts=8))
p.append(cylinder("Top", pcol, (0, 2.65, 0), (0, 2.8, 0), 0.32, 0.26, SCORCH, verts=8))
for k in range(4):
    a = k / 4 * math.tau + math.pi / 4
    sx, sz = math.sin(a), math.cos(a)
    p.append(box("Fin", pcol, (sx * 0.85, 1.0, sz * 0.85), (0.08, 1.4, 0.4), SCORCH, bevel=0.02, rot=(0, a, 0)))
for y in (0.6, 1.25, 1.9):
    p.append(cylinder("Band", pcol, (0, y, 0), (0, y + 0.06, 0), 0.82, 0.82, SCORCH, verts=8))
p.append(box("Light", pcol, (0.5, 2.2, -0.55), (0.12, 0.05, 0.05), RED))
body = join(p, "Pod_Body")
# Cut the door opening out of the front.
cut = box("Cut", pcol, (0, 1.3, -0.75), (0.95, 1.5, 0.5), POD)
boolean(body, cut)
if cut.name in bpy.data.objects:
    bpy.data.objects.remove(cut, do_unlink=True)
# Interior: padded shell, normals inward, a seat back and harness.
inner = [cylinder("InnerShell", pcol, (0, 0.38, 0), (0, 2.5, 0), 0.7, 0.62, PAD, verts=16),
    box("Seat", pcol, (0, 1.3, 0.5), (0.6, 1.3, 0.12), PAD, bevel=0.03),
    box("Strap", pcol, (-0.18, 1.5, 0.43), (0.06, 0.8, 0.02), RED),
    box("Strap", pcol, (0.18, 1.5, 0.43), (0.06, 0.8, 0.02), RED),
    box("Panel", pcol, (0.45, 1.6, -0.3), (0.05, 0.3, 0.3), RED)]
io = join(inner, "Pod_Inner")
bpy.context.view_layer.objects.active = io
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.mesh.flip_normals()
bpy.ops.object.mode_set(mode="OBJECT")
h = [box("Hatch", pcol, (0, 1.3, -0.74), (0.92, 1.45, 0.08), POD, bevel=0.02),
    box("HatchRim", pcol, (0, 1.3, -0.79), (0.7, 1.2, 0.03), SCORCH, bevel=0.01),
    box("Handle", pcol, (0.3, 1.3, -0.82), (0.05, 0.25, 0.04), RED)]
join(h, "Pod_Hatch")
# Dropship: a long armoured wedge with swept wings and engine pods.
d = [loft("Hull", pcol, [(-11, 0.6, 0.5, 1.0), (-7, 2.2, -0.2, 1.8), (6, 2.6, -0.3, 2.0), (11, 1.8, 0.0, 1.6)], POD, ring=8, power=4.0)]
for sx in (-1, 1):
    d.append(box("Wing", pcol, (sx * 5.0, 0.2, 3.0), (7.0, 0.35, 4.5), POD, bevel=0.05, rot=(0, sx * -0.35, sx * -0.08)))
    d.append(cylinder("Engine", pcol, (sx * 3.2, 0.3, 6.0), (sx * 3.2, 0.3, 11.5), 1.0, 0.8, SCORCH, verts=12))
    d.append(cylinder("Glow", pcol, (sx * 3.2, 0.3, 11.5), (sx * 3.2, 0.3, 11.6), 0.75, 0.75, RED, verts=12))
d.append(box("Cockpit", pcol, (0, 1.4, -8.0), (2.0, 0.5, 2.5), material("ShipGlass", (0.05, 0.1, 0.15), 0.05, 0.6), bevel=0.1, rot=(0.25, 0, 0)))
join(d, "Dropship_0")
if os.environ.get("HARROW_EXPORT", "1") == "1":
    export_glb(pcol, "pod.glb")
print("pod done", len(pcol.objects))
