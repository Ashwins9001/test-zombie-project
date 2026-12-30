"""Street cars -> assets/models/cars.glb

Car_0 sedan, Car_1 hatchback, Car_2 pickup. Origin on the ground under the
middle of the car, nose towards Godot -Z, about 1.8 m wide and 4.3 m long,
so they match the collision props.gd gives them: a low body box you can jump
onto (top at 0.78 m, under the 0.85 m a jump reaches) and a cabin box on top
(roof at 1.45 m), so you can climb hood -> roof.

Materials named "Paint" (swapped for each car's colour, or charred metal once
it burns), "Glass" (blackened when burned), "Lamp" / "Tail" (go dark when
burned). "Trim", "Rubber", "Chrome" are kept. Separate "Car_<n>_Hood" meshes
(the bonnet, pivot at its hinge) let an explosion blow the hood open.
All geometry is generated here, so it's free to use.
"""
import bpy, bmesh, math, os
from mathutils import Vector
exec(open(r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project\tools\blender\common.py").read())

PAINT = material("Paint", (0.45, 0.08, 0.06), 0.35, 0.3)
GLASS = material("Glass", (0.03, 0.05, 0.06), 0.05, 0.2)
TRIM = material("Trim", (0.05, 0.05, 0.05), 0.6, 0.1)
RUBBER = material("Rubber", (0.025, 0.025, 0.025), 0.9)
CHROME = material("Chrome", (0.7, 0.7, 0.72), 0.15, 1.0)
LAMP = material("Lamp", (0.9, 0.88, 0.75), 0.2, 0.0, emit=(1.0, 0.95, 0.8), emit_strength=1.5)
TAIL = material("Tail", (0.6, 0.04, 0.03), 0.3, 0.0, emit=(0.8, 0.05, 0.03), emit_strength=1.0)
PLATE = material("Plate", (0.85, 0.82, 0.7), 0.6)

col = fresh_collection("Cars")


def wheel(parts, x, z, r=0.34, w=0.24):
    side = 1 if x > 0 else -1
    parts.append(cylinder("tire", col, (x - side * w / 2, r, z), (x + side * w / 2, r, z), r, mat=RUBBER, verts=20))
    parts.append(cylinder("rim", col, (x + side * (w / 2 - 0.01), r, z), (x + side * (w / 2 + 0.005), r, z), r * 0.62, mat=CHROME, verts=16))
    parts.append(cylinder("hub", col, (x + side * (w / 2), r, z), (x + side * (w / 2 + 0.03), r, z), r * 0.2, mat=TRIM, verts=10))
    # Arch lip
    parts.append(cylinder("arch", col, (x - side * 0.02, r + 0.02, z), (x + side * 0.05, r + 0.02, z), r + 0.07, mat=TRIM, verts=20, cap=False))


def body_lofts(parts, lower, cabin, hw_cab):
    """lower: [(z, half_w, y_bot, y_top)], cabin: [(z, half_w, y_bot, y_top)]"""
    parts.append(loft("body", col, lower, PAINT, ring=24, power=4.0))
    parts.append(loft("cabin", col, cabin, GLASS, ring=20, power=3.2))


def lights(parts, zf, zr, yl, hw, tail_y=None):
    tail_y = tail_y or yl
    for s in (-1, 1):
        parts.append(box("head", col, (s * (hw - 0.22), yl, zf), (0.34, 0.11, 0.05), LAMP, bevel=0.015))
        parts.append(box("tail", col, (s * (hw - 0.2), tail_y, zr), (0.3, 0.12, 0.05), TAIL, bevel=0.015))
        parts.append(box("mirror", col, (s * (hw + 0.07), 0.98, -0.55), (0.12, 0.08, 0.14), PAINT, bevel=0.02))
        for zz in (-0.3, 0.55):
            parts.append(box("handle", col, (s * (hw + 0.005), 0.8, zz), (0.02, 0.025, 0.12), CHROME, bevel=0.005))
        parts.append(box("doorline", col, (s * (hw + 0.002), 0.62, 0.15), (0.01, 0.45, 0.01), TRIM))
    parts.append(box("grille", col, (0, yl - 0.02, zf + 0.01), (hw * 1.1, 0.14, 0.04), TRIM, bevel=0.01))
    parts.append(box("bumperF", col, (0, 0.38, zf + 0.02), (hw * 2 + 0.04, 0.18, 0.12), TRIM, bevel=0.03))
    parts.append(box("bumperR", col, (0, 0.4, zr - 0.02), (hw * 2 + 0.04, 0.18, 0.12), TRIM, bevel=0.03))
    parts.append(box("plate", col, (0, 0.5, zr - 0.06), (0.4, 0.1, 0.01), PLATE))


def hood(name, z0, z1, hw, y):
    """Bonnet panel, pivot at its rear hinge (z1)."""
    h = loft(name, col, [(z0, hw * 0.92, y - 0.04, y), (z1, hw * 0.96, y - 0.04, y + 0.015)], PAINT, ring=16, power=5.0)
    cur = bpy.context.scene.cursor.location.copy()
    bpy.context.scene.cursor.location = G(0, y, z1)
    bpy.ops.object.select_all(action="DESELECT")
    h.select_set(True)
    bpy.context.view_layer.objects.active = h
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    bpy.context.scene.cursor.location = cur
    return h


def sedan():
    p = []
    hw = 0.9
    lower = [(-2.15, hw - 0.06, 0.22, 0.62), (-2.0, hw - 0.02, 0.2, 0.74), (-1.4, hw, 0.2, 0.8), (-0.6, hw, 0.18, 0.8),
        (0.9, hw, 0.18, 0.8), (1.6, hw, 0.2, 0.82), (2.05, hw - 0.03, 0.22, 0.8), (2.17, hw - 0.08, 0.26, 0.66)]
    cabin = [(-0.85, 0.74, 0.78, 0.8), (-0.55, 0.78, 0.78, 1.38), (0.6, 0.78, 0.78, 1.45), (1.05, 0.76, 0.78, 1.36), (1.45, 0.72, 0.78, 0.8)]
    body_lofts(p, lower, cabin, 0.78)
    p.append(box("roof", col, (0, 1.455, 0.05), (1.5, 0.03, 1.15), PAINT, bevel=0.015))
    for x in (-hw + 0.02, hw - 0.02):
        for z in (-1.35, 1.35):
            wheel(p, x, z)
    lights(p, -2.14, 2.16, 0.66, hw, 0.72)
    join(p, "Car_0")
    hood("Car_0_Hood", -2.05, -0.75, hw, 0.81)


def hatch():
    p = []
    hw = 0.86
    lower = [(-2.0, hw - 0.06, 0.24, 0.62), (-1.85, hw - 0.02, 0.22, 0.76), (-1.2, hw, 0.2, 0.82), (1.4, hw, 0.2, 0.82),
        (1.85, hw - 0.03, 0.22, 0.82), (1.95, hw - 0.06, 0.26, 0.72)]
    cabin = [(-0.85, 0.72, 0.8, 0.82), (-0.45, 0.76, 0.8, 1.42), (1.4, 0.76, 0.8, 1.48), (1.75, 0.72, 0.8, 1.2), (1.9, 0.7, 0.8, 0.84)]
    body_lofts(p, lower, cabin, 0.76)
    p.append(box("roof", col, (0, 1.49, 0.5), (1.46, 0.03, 1.6), PAINT, bevel=0.015))
    p.append(box("spoiler", col, (0, 1.47, 1.65), (1.3, 0.04, 0.2), TRIM, bevel=0.01))
    for x in (-hw + 0.02, hw - 0.02):
        for z in (-1.25, 1.3):
            wheel(p, x, z, 0.32)
    lights(p, -1.99, 1.95, 0.66, hw, 0.95)
    join(p, "Car_1")
    hood("Car_1_Hood", -1.9, -0.75, hw, 0.83)


def pickup():
    p = []
    hw = 0.95
    lower = [(-2.2, hw - 0.06, 0.3, 0.72), (-2.05, hw - 0.02, 0.28, 0.86), (-1.0, hw, 0.28, 0.9), (0.3, hw, 0.28, 0.9),
        (0.32, hw, 0.28, 0.62), (2.15, hw, 0.28, 0.62), (2.2, hw - 0.04, 0.3, 0.6)]
    cabin = [(-0.95, 0.82, 0.88, 0.9), (-0.65, 0.84, 0.88, 1.5), (0.25, 0.84, 0.88, 1.55), (0.3, 0.8, 0.88, 0.9)]
    body_lofts(p, lower, cabin, 0.84)
    p.append(box("roof", col, (0, 1.56, -0.2), (1.62, 0.03, 0.85), PAINT, bevel=0.015))
    # Open bed: walls and a tailgate
    for s in (-1, 1):
        p.append(box("bedwall", col, (s * (hw - 0.04), 0.82, 1.25), (0.08, 0.4, 1.85), PAINT, bevel=0.01))
    p.append(box("bedfront", col, (0, 0.82, 0.36), (hw * 2, 0.4, 0.08), PAINT, bevel=0.01))
    p.append(box("gate", col, (0, 0.82, 2.16), (hw * 2, 0.4, 0.07), PAINT, bevel=0.01))
    p.append(box("bedfloor", col, (0, 0.63, 1.25), (hw * 2 - 0.16, 0.03, 1.8), TRIM))
    p.append(box("rack", col, (0, 1.62, -0.2), (1.4, 0.04, 0.05), CHROME))
    for x in (-hw + 0.02, hw - 0.02):
        for z in (-1.45, 1.45):
            wheel(p, x, z, 0.38, 0.27)
    lights(p, -2.19, 2.19, 0.76, hw, 0.8)
    join(p, "Car_2")
    hood("Car_2_Hood", -2.1, -0.95, hw, 0.91)


sedan()
hatch()
pickup()
for ob in list(col.objects):
    if not ob.hide_render:
        smooth_by_angle(ob, 35.0)
        if not ob.name.endswith("_Hood"):
            make_lods(ob) # parked cars line every street: cheaper further off
if os.environ.get("HARROW_EXPORT", "1") == "1":
    export_glb(col, "cars.glb")
for i, name in enumerate(("Car_0", "Car_1", "Car_2")):
    for ob in col.objects:
        if ob.name.startswith(name):
            ob.location.x += i * 3.0 - 3.0
            ob.location.y += 100.0
print("cars done", [o.name for o in col.objects])
