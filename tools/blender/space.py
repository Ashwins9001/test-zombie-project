"""Orbital station, Mars base and astronaut kit
-> assets/models/station.glb, mars.glb, astro_kit.glb

station.glb (Kestrel Station's interior, ISS-style): pieces sized for an 18 m
wide, 7.5 m tall module (the game's street width), laid along -z:
  Frame_0     a structural ring frame across the module (octagonal, with
              handrails and cable trays), placed every 6 m
  Rack_0      a wall rack: equipment drawers, a laptop on an arm, cargo bags
              strapped on, warning labels (x = wall side, faces +x)
  Porthole_0  a round window frame with bolts (the glass is the gap in the wall)
  Hatch_0     a square hatch ring with a hand wheel (closed sides, airlocks)
  Bag_0       a soft cargo bag (Velcro straps) that floats about
  Cupola_0    a seven-window observation cupola frame (for the big viewport)
  Light_0     a long LED light bar (emissive)
mars.glb (Tharsis outpost): Hab_0 (a pressurised module lying on legs),
  Dome_0 (a geodesic greenhouse dome), Rover_0 (six-wheeled), Solar_0 (a
  solar array on a mast), Mast_0 (comms antenna), MarsRock_0..2 (basalt rocks)
astro_kit.glb (zombie astronauts, joint-local like characters.py):
  AstroHelmet_0 (bubble helmet with a cracked gold visor; the face shows
  through), AstroPack_0 (life support backpack), AstroCuff_0 (glove ring),
  AstroBoot_0 (moon boot on the knee pivot), AstroSuit_0 (chest panel)

Materials swapped in game: Panel (station wall panel colour), Suit (each
astronaut's suit colour). Everything else is kept.
"""
import bpy, bmesh, math, os, random
from mathutils import Vector
exec(open(r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project\tools\blender\common.py").read())
random.seed(7)

PANEL = material("Panel", (0.86, 0.85, 0.8), 0.7, 0.0)
QUILT = material("Quilt", (0.92, 0.9, 0.84), 0.95, 0.0)
METAL = material("Metal", (0.55, 0.57, 0.6), 0.35, 0.85)
DARKM = material("DarkMetal", (0.12, 0.12, 0.13), 0.4, 0.7)
BAG = material("Bag", (0.85, 0.82, 0.72), 0.95, 0.0)
STRAP = material("Strap", (0.15, 0.25, 0.55), 0.8, 0.0)
SCREEN = material("Screen", (0.05, 0.2, 0.3), 0.2, 0.0, emit=(0.2, 0.6, 1.0), emit_strength=2.5)
LED = material("LED", (1.0, 1.0, 1.0), 0.2, 0.0, emit=(0.95, 0.97, 1.0), emit_strength=5.0)
WARN = material("Warn", (0.95, 0.7, 0.1), 0.6, 0.0)
REDL = material("RedLight", (1.0, 0.1, 0.05), 0.3, 0.0, emit=(1.0, 0.1, 0.05), emit_strength=4.0)
GLASS = material("Glass", (0.6, 0.7, 0.8), 0.05, 0.0, alpha=0.25)
RUST = material("MarsDust", (0.55, 0.3, 0.18), 0.95, 0.0)
WHITE = material("White", (0.88, 0.88, 0.86), 0.5, 0.1)
SOLAR = material("SolarCell", (0.05, 0.08, 0.2), 0.15, 0.6)
ROCK = material("Basalt", (0.28, 0.16, 0.11), 0.95, 0.0)
SUIT = material("Suit", (0.9, 0.9, 0.88), 0.8, 0.0)
VISOR = material("GoldVisor", (0.9, 0.65, 0.2), 0.08, 1.0, alpha=0.75)
BUBBLE = material("Bubble", (0.8, 0.85, 0.9), 0.02, 0.0, alpha=0.18)
GORE = material("Gore", (0.25, 0.02, 0.02), 0.3, 0.0)

W = 9.0 # module half-width
H = 7.5 # module height
C = 2.2 # corner chamfer


def octagon_ring(name, col, z, depth, inset, mat):
    """An octagonal frame following the module's walls, `inset` thick."""
    pts = [(-W + C, 0), (W - C, 0), (W, C), (W, H - C), (W - C, H), (-W + C, H), (-W, H - C), (-W, C)]
    parts = []
    for i in range(8):
        a = Vector((pts[i][0], pts[i][1], 0))
        b = Vector((pts[(i + 1) % 8][0], pts[(i + 1) % 8][1], 0))
        mid = (a + b) / 2
        d = b - a
        L = d.length
        ang = math.atan2(d.y, d.x)
        n = Vector((-d.y, d.x, 0)).normalized() # inward normal (polygon is CCW)
        c = mid + n * inset * 0.5
        parts.append(box(name, col, (c.x, c.y, z), (L + inset, inset, depth), mat, bevel=0.02, rot=(0, 0, ang)))
    return parts


def build_station():
    col = fresh_collection("Station")
    # Frame: the ring, a cable tray and handrails along the top chamfers.
    p = octagon_ring("Ring", col, 0, 0.35, 0.3, METAL)
    for sx in (-1, 1):
        p.append(box("Tray", col, (sx * (W - 1.3), H - 1.3, 0), (0.25, 0.25, 0.4), DARKM, bevel=0.02, rot=(0, 0, sx * 0.785)))
        p.append(box("Label", col, (sx * (W - 0.32), 3.6, 0.2), (0.02, 0.25, 0.08), WARN))
    p.append(box("Rail", col, (0, H - 0.35, 0.25), (3.0, 0.05, 0.05), WARN, bevel=0.01))
    join(p, "Frame_0")
    # Rack: drawers, a laptop on a swing arm, cargo bags, a light strip.
    p = [box("Body", col, (0, 2.8, 0), (0.5, 4.4, 2.6), PANEL, bevel=0.03)]
    for r in range(5):
        for c in range(2):
            p.append(box("Drawer", col, (-0.27, 1.0 + r * 0.8, -0.62 + c * 1.24), (0.04, 0.62, 1.1), QUILT, bevel=0.015))
            p.append(box("Handle", col, (-0.31, 1.0 + r * 0.8, -0.62 + c * 1.24), (0.03, 0.05, 0.4), DARKM))
    p.append(box("Arm", col, (-0.6, 3.0, 0.6), (0.7, 0.05, 0.05), METAL))
    p.append(box("Laptop", col, (-1.0, 3.0, 0.6), (0.3, 0.02, 0.4), DARKM, rot=(0, 0, 0.0)))
    p.append(box("Lid", col, (-1.15, 3.17, 0.6), (0.02, 0.3, 0.4), DARKM, rot=(0, 0, -0.35)))
    p.append(box("Display", col, (-1.14, 3.17, 0.6), (0.005, 0.26, 0.36), SCREEN, rot=(0, 0, -0.35)))
    for k in range(3):
        bz = random.uniform(-0.9, 0.9)
        p.append(box("Bag", col, (-0.45, 5.3 + random.uniform(-0.2, 0.2), bz), (0.4, 0.5, 0.6), BAG, bevel=0.08))
        p.append(box("Strap", col, (-0.66, 5.3, bz), (0.02, 0.55, 0.06), STRAP))
    p.append(box("Status", col, (-0.27, 0.45, 0.9), (0.02, 0.06, 0.06), REDL))
    join(p, "Rack_0")
    # Porthole frame (in the yz plane, faces +x).
    p = [cylinder("Rim", col, (-0.12, 0, 0), (0.12, 0, 0), 0.95, 0.95, METAL, verts=32)]
    bolts = []
    for k in range(12):
        a = k * math.tau / 12
        p.append(cylinder("Bolt", col, (-0.16, math.cos(a) * 0.86, math.sin(a) * 0.86), (-0.12, math.cos(a) * 0.86, math.sin(a) * 0.86), 0.035, 0.035, DARKM, verts=8))
    rim = join(p, "Porthole_0")
    hole = cylinder("Hole", col, (-0.5, 0, 0), (0.5, 0, 0), 0.75, 0.75, None, verts=32)
    boolean(rim, hole)
    # Hatch: a square ring with a hand wheel (faces +z).
    p = [box("Top", col, (0, 2.3, 0), (2.4, 0.3, 0.3), METAL, bevel=0.05), box("Bot", col, (0, 0.15, 0), (2.4, 0.3, 0.3), METAL, bevel=0.05)]
    p += [box("Side", col, (sx * 1.05, 1.22, 0), (0.3, 2.0, 0.3), METAL, bevel=0.05) for sx in (-1, 1)]
    p.append(box("Door", col, (0, 1.22, -0.05), (1.8, 1.85, 0.12), PANEL, bevel=0.04))
    p.append(cylinder("Wheel", col, (0, 1.22, 0.02), (0, 1.22, 0.08), 0.35, 0.35, DARKM, verts=20))
    p.append(box("Stripe", col, (0, 2.3, 0.16), (2.3, 0.08, 0.01), WARN))
    join(p, "Hatch_0")
    # Floating cargo bag.
    p = [box("Bag", col, (0, 0, 0), (0.6, 0.4, 0.8), BAG, bevel=0.1), box("Strap", col, (0, 0, 0), (0.62, 0.42, 0.08), STRAP)]
    join(p, "Bag_0")
    # Cupola: seven window frames (one round top, six trapezoids round it).
    p = [cylinder("TopRim", col, (0, 1.8, 0), (0, 2.0, 0), 1.0, 1.0, METAL, verts=24)]
    for k in range(6):
        a = k * math.tau / 6
        c = Vector((math.cos(a) * 1.55, 1.2, math.sin(a) * 1.55))
        p.append(box("Mullion", col, tuple(c * 1.0 + Vector((0, 0, 0))), (0.12, 1.4, 0.12), METAL, rot=(math.sin(a) * 0.5, 0, -math.cos(a) * 0.5)))
    p.append(cylinder("Base", col, (0, 0.0, 0), (0, 0.4, 0), 2.0, 2.0, METAL, verts=24))
    join(p, "Cupola_0")
    p = [box("Bar", col, (0, 0, 0), (0.18, 0.06, 5.0), LED), box("Housing", col, (0, 0.04, 0), (0.24, 0.04, 5.1), METAL)]
    join(p, "Light_0")
    return col


def build_mars():
    col = fresh_collection("Mars")
    # Hab module: a long pressurised cylinder on four legs, ribs, door, windows.
    p = [cylinder("Hull", col, (0, 2.2, -5.0), (0, 2.2, 5.0), 2.0, 2.0, WHITE, verts=28)]
    for z in (-5.0, 5.0):
        p.append(sphere("Cap", col, (0, 2.2, z), 2.0, WHITE, scale=(1.0, 1.0, 0.45), segs=20))
    for z in (-3.5, -1.2, 1.2, 3.5):
        p.append(cylinder("Rib", col, (0, 2.2, z - 0.1), (0, 2.2, z + 0.1), 2.06, 2.06, METAL, verts=28))
    for sx in (-1, 1):
        for z in (-3.8, 3.8):
            p.append(cylinder("Leg", col, (sx * 1.2, 0, z), (sx * 1.0, 1.2, z), 0.12, 0.1, METAL, verts=8))
    for z in (-2.4, 0.0, 2.4):
        p.append(cylinder("Window", col, (1.95, 2.6, z), (2.05, 2.6, z), 0.35, 0.35, SCREEN, verts=16))
    p.append(box("Door", col, (0, 1.3, 5.75), (1.3, 1.9, 0.2), METAL, bevel=0.05))
    p.append(box("Dust", col, (0, 0.6, 0), (3.6, 0.2, 9.0), RUST, bevel=0.05))
    join(p, "Hab_0")
    # Geodesic greenhouse dome (icosphere frame + glass skin).
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2, radius=5.0, location=(0, 0, 0))
    ico = bpy.context.active_object
    for c in ico.users_collection:
        c.objects.unlink(ico)
    col.objects.link(ico)
    bm = bmesh.new()
    bm.from_mesh(ico.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < -0.2], context="VERTS")
    bm.to_mesh(ico.data)
    bm.free()
    frame = ico.copy()
    frame.data = ico.data.copy()
    col.objects.link(frame)
    wf = frame.modifiers.new("Wire", "WIREFRAME")
    wf.thickness = 0.12
    frame.data.materials.append(METAL)
    ico.data.materials.append(GLASS)
    ring = cylinder("DomeRing", col, (0, 0, 0), (0, 0.6, 0), 5.1, 5.1, WHITE, verts=32)
    join([ico, frame, ring], "Dome_0")
    # Rover: chassis, cab, six wheels, mast.
    p = [box("Chassis", col, (0, 1.0, 0), (2.4, 0.5, 4.6), WHITE, bevel=0.1),
        box("Cab", col, (0, 1.7, -1.0), (2.0, 1.0, 2.0), WHITE, bevel=0.2),
        box("Glass", col, (0, 1.85, -2.0), (1.8, 0.6, 0.05), SCREEN, rot=(0.3, 0, 0)),
        box("Bed", col, (0, 1.35, 1.3), (2.2, 0.2, 1.9), METAL, bevel=0.03),
        cylinder("Mast", col, (0.8, 2.2, 1.5), (0.8, 3.2, 1.5), 0.04, 0.03, METAL, verts=8),
        cylinder("Dish", col, (0.8, 3.2, 1.5), (0.8, 3.35, 1.4), 0.3, 0.05, WHITE, verts=16)]
    for sx in (-1, 1):
        for z in (-1.6, 0.0, 1.6):
            p.append(cylinder("Wheel", col, (sx * 1.15, 0.5, z), (sx * 1.55, 0.5, z), 0.5, 0.5, DARKM, verts=16))
            p.append(cylinder("Hub", col, (sx * 1.56, 0.5, z), (sx * 1.6, 0.5, z), 0.2, 0.2, METAL, verts=12))
    join(p, "Rover_0")
    p = [cylinder("Post", col, (0, 0, 0), (0, 2.4, 0), 0.08, 0.06, METAL, verts=10),
        box("Array", col, (0, 2.6, 0), (4.0, 0.06, 2.0), SOLAR, rot=(0.5, 0, 0)),
        box("Frame", col, (0, 2.58, 0), (4.1, 0.04, 2.1), METAL, rot=(0.5, 0, 0))]
    join(p, "Solar_0")
    p = [cylinder("Tower", col, (0, 0, 0), (0, 9.0, 0), 0.25, 0.08, METAL, verts=8),
        cylinder("Dish", col, (0, 7.0, 0), (0, 7.4, -0.6), 1.2, 0.1, WHITE, verts=20),
        sphere("Beacon", col, (0, 9.1, 0), 0.12, REDL)]
    join(p, "Mast_0")
    for k in range(3):
        r = sphere("Rock", col, (0, 0.5, 0), 1.0, ROCK, scale=(1.3, 0.7, 1.0), segs=12)
        d = r.modifiers.new("Disp", "DISPLACE")
        tex = bpy.data.textures.new("rockn%d" % k, "VORONOI")
        tex.noise_scale = 0.6
        d.texture = tex
        d.strength = 0.35
        r.scale = (1.0 + k * 0.4, 1.0, 1.0 + k * 0.2)
        apply_all(r)
        bpy.ops.object.select_all(action="DESELECT")
        r.select_set(True)
        bpy.context.view_layer.objects.active = r
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        r.name = "MarsRock_%d" % k
    return col


def build_astro():
    col = fresh_collection("AstroKit")
    # Bubble helmet with a cracked, half-raised gold visor.
    p = [sphere("Bubble", col, (0, 0.11, 0.0), 0.19, BUBBLE, segs=24),
        cylinder("Neck", col, (0, -0.05, 0), (0, 0.0, 0), 0.16, 0.17, SUIT, verts=24),
        cylinder("Seal", col, (0, -0.07, 0), (0, -0.04, 0), 0.18, 0.18, METAL, verts=24)]
    vis = sphere("Visor", col, (0, 0.16, -0.01), 0.195, VISOR, scale=(1.0, 0.55, 1.0), segs=24)
    bm = bmesh.new()
    bm.from_mesh(vis.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.y < 0.05 or (v.co.x > 0.03 and v.co.z < 0.02)], context="VERTS") # broken out on one side
    bm.to_mesh(vis.data)
    bm.free()
    p.append(vis)
    p.append(box("Lamp", col, (0.15, 0.2, -0.05), (0.04, 0.04, 0.06), WHITE))
    p.append(box("Crack", col, (-0.05, 0.12, -0.185), (0.08, 0.004, 0.003), GORE, rot=(0, 0, 0.6)))
    join(p, "AstroHelmet_0")
    p = [box("Pack", col, (0, 0.33, 0.22), (0.4, 0.5, 0.18), SUIT, bevel=0.04),
        box("Panel", col, (0, 0.45, 0.315), (0.25, 0.15, 0.01), SCREEN),
        cylinder("Hose", col, (0.15, 0.55, 0.15), (0.12, 0.62, -0.05), 0.025, 0.025, DARKM, verts=8)]
    join(p, "AstroPack_0")
    p = [box("ChestBox", col, (0, 0.38, -0.17), (0.24, 0.14, 0.08), SUIT, bevel=0.02),
        box("Dial", col, (0.06, 0.4, -0.215), (0.05, 0.05, 0.01), REDL),
        box("Flag", col, (-0.2, 0.47, -0.02), (0.01, 0.06, 0.09), STRAP)]
    join(p, "AstroSuit_0")
    p = [cylinder("Cuff", col, (0, -0.24, 0), (0, -0.29, 0), 0.07, 0.07, METAL, verts=16),
        cylinder("Glove", col, (0, -0.29, 0), (0, -0.36, 0), 0.065, 0.06, SUIT, verts=16)]
    join(p, "AstroCuff_0")
    p = [cylinder("Boot", col, (0, -0.28, -0.02), (0, -0.48, -0.02), 0.1, 0.11, SUIT, verts=16),
        box("Sole", col, (0, -0.47, -0.06), (0.16, 0.06, 0.32), DARKM, bevel=0.02)]
    join(p, "AstroBoot_0")
    return col


st = build_station()
ma = build_mars()
ak = build_astro()
if os.environ.get("HARROW_EXPORT", "1") == "1":
    export_glb(st, "station.glb")
    export_glb(ma, "mars.glb")
    export_glb(ak, "astro_kit.glb")
for c, y0 in ((st, 0.0), (ma, 30.0), (ak, 60.0)):
    c.hide_viewport = False
    bpy.context.view_layer.layer_collection.children[c.name].exclude = False
    for i, ob in enumerate(o for o in c.objects if not o.hide_render):
        ob.location = (i * 12.0 - 30.0, 120.0 + y0, 0.0) if c is not ak else (i * 0.6 - 2.0, 120.0 + y0, 1.2)
print("space done", [len(c.objects) for c in (st, ma, ak)])
