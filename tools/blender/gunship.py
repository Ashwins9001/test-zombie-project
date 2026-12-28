"""The 'Corvid' attack gunship for Mercy General (chapter 6) -> assets/models/gunship.glb

An original Hind-style gunship: stepped tandem cockpit (gunner bubble in front,
raised pilot bubble behind), armoured troop cabin with big open doors, stub
wings with rocket pods and missile rails, a chin turret, twin engines and a
five-blade rotor.

It must fit heli.gd's collision (cabin floor at y 0.9, cabin x +-1.25,
z -1.9..1.9) and keep the pilot's view clear: from the eye at (0, 2.22, -3.0)
only thin canopy frames sit in front. Object names the game looks for:
  Rotor, TailRotor       spun by heli.gd (rotor about Y, tail rotor about X)
  Glass*, FrameGunner    canopy panes and the front bubble's frame, hidden
                         from inside the cockpit (FramePilot stays)
  Missile_0..3           rail missiles, hidden as the pilot fires them
"""
import bpy, math, os
exec(open(os.path.join(os.path.dirname(bpy.data.filepath) if False else r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project\tools\blender", "common.py")).read())

col = fresh_collection("Gunship")

HULL = material("Hull", (0.20, 0.22, 0.19), 0.55, 0.45)
DARK = material("HullDark", (0.05, 0.055, 0.06), 0.5, 0.6)
METAL = material("Metal", (0.32, 0.32, 0.33), 0.35, 0.9)
ACCENT = material("Accent", (0.42, 0.08, 0.04), 0.6, 0.2)
BONE = material("Bone", (0.78, 0.74, 0.62), 0.7, 0.0)
GLASS = material("Glass", (0.35, 0.55, 0.6), 0.05, 0.0, alpha=0.15)
TIRE = material("Tire", (0.03, 0.03, 0.03), 0.9, 0.0)
RED = material("Lamp_Red", (1, 0.1, 0.05), 0.4, 0.0, emit=(1, 0.08, 0.03), emit_strength=6)
GREEN = material("Lamp_Green", (0.1, 1, 0.2), 0.4, 0.0, emit=(0.1, 1, 0.25), emit_strength=6)
HOT = material("Exhaust", (0.3, 0.12, 0.05), 0.5, 0.3, emit=(1.0, 0.35, 0.1), emit_strength=2.5)

parts = []

# ---------------------------------------------------------------- fuselage
# Main body: cabin, then tapering up into the tail boom.
body = loft("Body", col, [
    (-1.9, 1.32, 0.28, 3.08),
    (-0.5, 1.36, 0.25, 3.12),
    (1.9, 1.32, 0.30, 3.08),
    (2.7, 1.05, 0.75, 3.02),
    (3.7, 0.62, 1.55, 2.95),
    (6.0, 0.42, 1.95, 2.85),
    (8.9, 0.26, 2.25, 2.72),
], HULL, ring=28, power=3.2)
# Hollow cabin and big doors on both sides.
inside = box("CutCabin", col, (0, 1.95, 0.0), (2.48, 2.1, 3.72))
doors = box("CutDoors", col, (0, 1.85, -0.1), (3.4, 1.85, 3.0))
boolean(body, inside)
boolean(body, doors)
parts.append(body)

# Cockpit tub (below the canopy rim). Open on top so the cockpit floor shows.
tub = loft("Tub", col, [
    (-1.95, 1.26, 0.30, 0.97),
    (-3.3, 1.02, 0.36, 0.97),
    (-3.66, 0.80, 0.42, 0.97),
    (-4.7, 0.62, 0.50, 0.97),
    (-5.08, 0.30, 0.74, 0.97),
    (-5.15, 0.08, 0.84, 0.95),
], HULL, ring=16, power=3.0, open_top=True)
sol = tub.modifiers.new("Solid", "SOLIDIFY")
sol.thickness = 0.05
parts.append(tub)
parts.append(box("ChinPlate", col, (0, 0.62, -4.2), (1.1, 0.06, 1.0), HULL))

# Armour plates bolted to the cockpit flanks and a red stripe along the boom.
for side in (-1, 1):
    plate = box("Armor", col, (side * 1.07, 0.62, -2.7), (0.06, 0.5, 1.4), HULL, bevel=0.02)
    plate.rotation_euler[1] = side * -0.12
    parts.append(plate)
    parts.append(box("Stripe", col, (side * 0.44, 2.55, 5.0), (0.02, 0.12, 3.6), ACCENT))
    parts.append(box("Sponson", col, (side * 1.36, 0.55, 0.95), (0.35, 0.45, 1.3), HULL, bevel=0.06))
    # Step plate below each door.
    parts.append(box("Step", col, (side * 1.45, 0.28, -0.4), (0.25, 0.05, 1.6), METAL))

# ---------------------------------------------------------------- canopies
# Pilot (rear, raised) and gunner (front, low). Each is one glass mesh plus a
# frame made from its edges with a wireframe modifier.
pv = [
    (-1.0, 0.97, -2.0), (1.0, 0.97, -2.0), (1.0, 0.97, -3.3), (-1.0, 0.97, -3.3),
    (-0.78, 0.97, -3.66), (0.78, 0.97, -3.66),
    (-0.72, 2.78, -2.0), (0.72, 2.78, -2.0), (0.62, 2.74, -3.12), (-0.62, 2.74, -3.12),
    (-0.6, 1.82, -3.66), (0.6, 1.82, -3.66),
]
pf = [(1, 2, 8, 7), (0, 6, 9, 3), (6, 7, 8, 9), (9, 8, 11, 10), (2, 5, 11, 8), (3, 9, 10, 4)]
gv = [
    (-0.78, 0.97, -3.66), (0.78, 0.97, -3.66), (-0.6, 0.97, -4.7), (0.6, 0.97, -4.7),
    (-0.6, 1.82, -3.66), (0.6, 1.82, -3.66), (-0.42, 1.62, -4.55), (0.42, 1.62, -4.55),
    (0.0, 1.12, -5.08),
]
gf = [(4, 5, 7, 6), (1, 3, 7, 5), (0, 4, 6, 2), (6, 7, 8), (3, 8, 7), (2, 6, 8)]
for nm, v, f in (("Pilot", pv, pf), ("Gunner", gv, gf)):
    glass = poly_mesh("Glass" + nm, col, v, f, GLASS)
    frame = poly_mesh("Frame" + nm, col, v, f, DARK)
    w = frame.modifiers.new("Wire", "WIREFRAME")
    w.thickness = 0.04
    w.use_even_offset = True
    # Kept separate from the hull: the gunner's frame is hidden from the
    # pilot's seat (it would sit right in the middle of the view).
# Back of the pilot canopy closes against the cabin bulkhead.
parts.append(box("CanopyBack", col, (0, 1.9, -1.96), (2.0, 1.8, 0.08), HULL))

# ---------------------------------------------------------------- engines and rotor mast
for side in (-1, 1):
    x = side * 0.66
    nac = loft("Nacelle", col, [
        (-1.7, 0.30, 3.05, 3.62, x),
        (-1.45, 0.42, 2.98, 3.78, x),
        (1.2, 0.44, 2.98, 3.80, x),
        (1.9, 0.34, 3.05, 3.66, x + side * 0.08),
    ], HULL, ring=20, power=2.3)
    parts.append(nac)
    parts.append(cylinder("Intake", col, (x, 3.34, -1.72), (x, 3.34, -1.6), 0.24, 0.24, DARK))
    parts.append(cylinder("IntakeCone", col, (x, 3.34, -1.85), (x, 3.34, -1.6), 0.02, 0.14, METAL))
    # Exhausts bend outwards so they don't cook the tail.
    parts.append(cylinder("Exhaust", col, (x + side * 0.08, 3.36, 1.85), (x + side * 0.42, 3.4, 2.5), 0.24, 0.26, METAL))
    parts.append(cylinder("ExhaustGlow", col, (x + side * 0.4, 3.4, 2.47), (x + side * 0.43, 3.4, 2.53), 0.2, 0.2, HOT))
parts.append(box("Hump", col, (0, 3.35, 0.2), (0.9, 0.55, 2.6), HULL, bevel=0.15))
parts.append(cylinder("Mast", col, (0, 3.5, 0.0), (0, 4.05, 0.0), 0.16, 0.12, METAL))
parts.append(cylinder("Jammer", col, (0, 3.55, 1.75), (0, 3.95, 1.75), 0.16, 0.12, DARK)) # IR jammer behind the mast
parts.append(cylinder("Antenna", col, (0.2, 3.1, -1.4), (0.2, 3.65, -1.25), 0.015, 0.008, DARK))

# ---------------------------------------------------------------- stub wings and weapons
for side in (-1, 1):
    wing = poly_mesh("Wing", col, [
        (side * 1.25, 2.88, 0.95), (side * 1.25, 2.88, 2.35), (side * 3.75, 2.55, 2.25), (side * 3.75, 2.55, 1.35),
        (side * 1.25, 2.70, 0.95), (side * 1.25, 2.70, 2.35), (side * 3.75, 2.43, 2.25), (side * 3.75, 2.43, 1.35),
    ], [(0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (3, 2, 6, 7), (0, 3, 7, 4), (1, 5, 6, 2)], HULL)
    add_bevel(wing, 0.03)
    parts.append(wing)
    # Rocket pod (inner pylon): a fat tube with a honeycomb of tube mouths.
    px, py = side * 2.15, 2.22
    parts.append(box("Pylon", col, (px, 2.55, 1.7), (0.12, 0.3, 0.9), DARK))
    parts.append(cylinder("Pod", col, (px, py, 0.55), (px, py, 2.55), 0.27, 0.27, HULL, verts=20))
    parts.append(cylinder("PodNose", col, (px, py, 0.42), (px, py, 0.56), 0.22, 0.27, METAL, verts=20))
    for k in range(7):
        a = k * math.tau / 6.0
        ox, oy = (0, 0) if k == 6 else (math.cos(a) * 0.13, math.sin(a) * 0.13)
        parts.append(cylinder("Tube", col, (px + ox, py + oy, 0.40), (px + ox, py + oy, 0.43), 0.045, 0.045, DARK, verts=8))
    parts.append(box("PodBand", col, (px, py, 2.3), (0.56, 0.56, 0.06), ACCENT))
    # Missile rail (outer pylon) with two missiles.
    mx = side * 3.2
    parts.append(box("Rail", col, (mx, 2.38, 1.75), (0.1, 0.12, 1.4), DARK))
    for j, dy in enumerate((-0.18, 0.18)):
        idx = (0 if side < 0 else 2) + j
        mxx = mx + dy
        mparts = [
            cylinder("MBody", col, (mxx, 2.15, 0.85), (mxx, 2.15, 2.45), 0.075, 0.075, BONE, verts=12),
            cylinder("MNose", col, (mxx, 2.15, 0.62), (mxx, 2.15, 0.86), 0.0, 0.075, ACCENT, verts=12),
        ]
        for q in range(4):
            a = q * math.pi / 2.0 + math.pi / 4.0
            mparts.append(box("MFin", col, (mxx + math.cos(a) * 0.11, 2.15 + math.sin(a) * 0.11, 2.3), (0.015, 0.13, 0.22), DARK,
                rot=(0, 0, a)))
        m = join(mparts, "Missile_%d" % idx)
    # Wingtip lights.
    parts.append(sphere("Nav", col, (side * 3.78, 2.5, 1.8), 0.07, RED if side < 0 else GREEN))

# Chin turret: a ball with twin barrels under the gunner.
parts.append(sphere("Turret", col, (0, 0.42, -4.45), 0.3, DARK, segs=20))
parts.append(box("TurretMount", col, (0, 0.6, -4.45), (0.3, 0.2, 0.4), HULL))
for side in (-1, 1):
    parts.append(cylinder("Barrel", col, (side * 0.07, 0.38, -4.6), (side * 0.07, 0.38, -5.45), 0.035, 0.03, METAL, verts=10))
parts.append(sphere("Sensor", col, (0.45, 0.55, -4.0), 0.14, METAL))
parts.append(sphere("SensorEye", col, (0.45, 0.55, -4.13), 0.07, RED))

# ---------------------------------------------------------------- tail
fin = poly_mesh("Fin", col, [
    (-0.07, 2.6, 7.4), (-0.07, 2.6, 8.9), (-0.07, 4.45, 9.3), (-0.07, 4.45, 8.65),
    (0.07, 2.6, 7.4), (0.07, 2.6, 8.9), (0.07, 4.45, 9.3), (0.07, 4.45, 8.65),
], [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (3, 7, 6, 2), (0, 4, 7, 3), (1, 2, 6, 5)], HULL)
add_bevel(fin, 0.02)
parts.append(fin)
for side in (-1, 1):
    parts.append(box("Stabilizer", col, (side * 0.85, 2.5, 7.3), (1.4, 0.06, 0.6), HULL, bevel=0.02))
parts.append(cylinder("TailHub", col, (-0.08, 3.6, 8.9), (-0.42, 3.6, 8.9), 0.1, 0.08, METAL))
parts.append(sphere("TailLight", col, (0, 4.5, 9.2), 0.06, RED))

# ---------------------------------------------------------------- landing gear
for side in (-1, 1):
    parts.append(cylinder("Strut", col, (side * 1.4, 0.75, 1.0), (side * 1.55, 0.38, 1.0), 0.07, 0.06, METAL))
    parts.append(cylinder("Wheel", col, (side * 1.42, 0.38, 1.0), (side * 1.72, 0.38, 1.0), 0.38, 0.38, TIRE, verts=20))
parts.append(cylinder("NoseStrut", col, (0, 0.55, -4.0), (0, 0.28, -4.0), 0.05, 0.05, METAL))
for side in (-1, 1):
    parts.append(cylinder("NoseWheel", col, (side * 0.05, 0.28, -4.0), (side * 0.22, 0.28, -4.0), 0.28, 0.28, TIRE, verts=16))

# Hull number on the boom (a text object turned into a mesh).
for side in (-1, 1):
    bpy.ops.object.text_add()
    t = bpy.context.object
    t.data.body = "HB-07"
    t.data.size = 0.42
    t.data.extrude = 0.004
    t.data.align_x = "CENTER"
    t.data.materials.append(BONE)
    for c in t.users_collection:
        c.objects.unlink(t)
    col.objects.link(t)
    t.location = G(side * 0.47, 2.42, 4.6)
    t.rotation_euler = (math.pi / 2.0, 0.0, side * math.pi / 2.0)
    bpy.context.view_layer.objects.active = t
    bpy.ops.object.convert(target="MESH")
    parts.append(t)

hull = join(parts, "Hull")
smart_uv(hull)

# ---------------------------------------------------------------- rotors (separate, spun in game)
rotor_parts = [cylinder("Hub", col, (0, 3.95, 0), (0, 4.2, 0), 0.32, 0.26, METAL, verts=20)]
for k in range(5):
    a = k * math.tau / 5.0
    blade = box("Blade", col, (math.sin(a) * 3.75, 4.08, math.cos(a) * 3.75), (0.42, 0.05, 7.2), DARK, rot=(0, a, 0.0))
    rotor_parts.append(blade)
    rotor_parts.append(box("Tip", col, (math.sin(a) * 7.25, 4.08, math.cos(a) * 7.25), (0.43, 0.052, 0.3), BONE, rot=(0, a, 0)))
rotor = join(rotor_parts, "Rotor")
tail_parts = []
for k in range(3):
    a = k * math.tau / 3.0
    tail_parts.append(box("TBlade", col, (-0.45, 3.6 + math.cos(a) * 0.7, 8.9 + math.sin(a) * 0.7), (0.04, 1.4, 0.2), DARK, rot=(a, 0, 0)))
tail = join(tail_parts, "TailRotor")
# Put each rotor's origin on its hub so the game can spin it in place.
for ob, pivot in ((rotor, G(0, 4.08, 0)), (tail, G(-0.45, 3.6, 8.9))):
    bpy.context.scene.cursor.location = pivot
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
bpy.context.scene.cursor.location = (0, 0, 0)

for ob in col.objects:
    if ob.type == "MESH" and not ob.hide_render:
        smooth_by_angle(ob, 35)
print("gunship parts:", [o.name for o in col.objects if not o.hide_render])
print("tris:", sum(len(o.data.polygons) for o in col.objects if o.type == "MESH" and not o.hide_render))
frame_view(col)
if os.environ.get("HARROW_EXPORT", "1") == "1":
    export_glb(col, "gunship.glb")
