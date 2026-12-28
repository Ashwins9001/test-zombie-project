"""Skyline landmarks for backdrop.gd -> assets/models/{ferris,carrier,cathedral}.glb

Big, low-detail silhouettes seen from 150-400 m away through fog and haze:
  ferris.glb     FerrisFrame (A-frame legs) + FerrisWheel (origin on the hub, turned by the game)
  carrier.glb    Carrier: a crashed fleet carrier broken in two, bow dug into the dunes
  cathedral.glb  Cathedral: gothic nave, twin spired towers, flying buttresses, rose window
All generated here, so they're free to use.
"""
import bpy, bmesh, math, os
from mathutils import Vector
exec(open(r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project\tools\blender\common.py").read())


# ---------------------------------------------------------------- Ferris wheel
def build_ferris():
    col = fresh_collection("Ferris")
    steel = material("FerrisSteel", (0.75, 0.74, 0.7), 0.5, 0.7)
    red = material("FerrisRed", (0.7, 0.12, 0.08), 0.6, 0.2)
    bulbs = material("FerrisBulbs", (1.0, 0.85, 0.6), 0.4, 0.0, emit=(1.0, 0.8, 0.5), emit_strength=1.5)
    R, HUB = 20.0, 23.0
    frame = []
    for side in (-1, 1):
        for fz in (-1, 1):
            frame.append(cylinder("Leg", col, (side * 2.2, HUB, 0), (side * 3.5, 0, fz * 11.0), 0.45, 0.6, steel, verts=10))
    frame.append(cylinder("Axle", col, (-3.0, HUB, 0), (3.0, HUB, 0), 0.8, 0.8, steel, verts=16))
    frame.append(box("Booth", col, (0, 1.5, -9.0), (6, 3, 3), red))
    join(frame, "FerrisFrame")
    wheel = []
    for side in (-1.8, 1.8):
        bm = bmesh.new()
        bmesh.ops.create_circle(bm, segments=48, radius=R)
        ring = mesh_object("RimPath", bm, col)
        ring.location = G(side, HUB, 0)
        ring.rotation_euler = (0, math.pi / 2, 0)
        sk = ring.modifiers.new("Skin", "SKIN")
        for v in ring.data.skin_vertices[0].data:
            v.radius = (0.35, 0.35)
        ring.data.materials.append(red)
        wheel.append(ring)
        # Light bulbs along the rim.
        for k in range(24):
            a = k * math.tau / 24
            wheel.append(sphere("Bulb", col, (side, HUB + math.cos(a) * (R + 0.4), math.sin(a) * (R + 0.4)), 0.25, bulbs, segs=6))
    for k in range(16):
        a = k * math.tau / 16
        tip = (0, HUB + math.cos(a) * R, math.sin(a) * R)
        for side in (-1.8, 1.8):
            wheel.append(cylinder("Spoke", col, (side * 0.6, HUB, 0), (side, tip[1], tip[2]), 0.12, 0.12, steel, verts=6))
        # Gondola hanging below the rim point.
        wheel.append(cylinder("Hanger", col, (0, tip[1], tip[2]), (0, tip[1] - 1.2, tip[2]), 0.08, 0.08, steel, verts=6))
        wheel.append(box("Gondola", col, (0, tip[1] - 2.2, tip[2]), (2.6, 1.8, 1.8), red if k % 2 else steel, bevel=0.2))
    w = join(wheel, "FerrisWheel")
    bpy.context.scene.cursor.location = G(0, HUB, 0)
    bpy.ops.object.select_all(action="DESELECT")
    w.select_set(True)
    bpy.context.view_layer.objects.active = w
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    bpy.context.scene.cursor.location = (0, 0, 0)
    return col


# ---------------------------------------------------------------- crashed carrier
def build_carrier():
    col = fresh_collection("Carrier")
    grey = material("NavyGrey", (0.34, 0.36, 0.38), 0.6, 0.5)
    deck = material("DeckDark", (0.12, 0.12, 0.13), 0.8, 0.2)
    rust = material("HullRust", (0.38, 0.2, 0.12), 0.85, 0.4)
    white = material("DeckPaint", (0.75, 0.72, 0.6), 0.7, 0.0)
    red = material("BeaconRed", (1, 0.1, 0.05), 0.4, 0.0, emit=(1, 0.08, 0.04), emit_strength=8.0)
    pieces = []
    # Bow half: dug nose-first into the sand, tilted.
    bow = loft("Bow", col, [
        (0.0, 15.0, -6.0, 6.0), (40.0, 15.5, -7.0, 6.5), (70.0, 11.0, -6.0, 6.5), (88.0, 3.0, -2.0, 6.5),
    ], grey, ring=20, power=3.0)
    bow_deck = box("BowDeck", col, (0, 6.8, 40.0), (34.0, 0.6, 80.0), deck)
    bow_parts = [bow, bow_deck, box("Stripe", col, (0, 7.15, 40.0), (0.6, 0.05, 76.0), white),
        box("RustBand", col, (0, -2.0, 40.0), (31.5, 3.0, 70.0), rust)]
    b = join(bow_parts, "BowHalf")
    b.location = G(0, 0, -6)
    b.rotation_euler = (math.radians(-9), math.radians(4), math.radians(3))
    pieces.append(b)
    # Stern half, with the island; broken off and leaning the other way.
    stern = loft("Stern", col, [
        (-90.0, 12.0, -5.0, 6.5), (-70.0, 15.0, -6.5, 6.5), (-4.0, 15.5, -7.0, 6.0),
    ], grey, ring=20, power=3.0)
    stern_deck = box("SternDeck", col, (0, 6.8, -45.0), (34.0, 0.6, 86.0), deck)
    island = [stern, stern_deck, box("RustBand2", col, (0, -2.0, -45.0), (31.5, 3.0, 80.0), rust)]
    island.append(box("Island", col, (11.0, 15.0, -40.0), (7.0, 16.0, 24.0), grey, bevel=0.3))
    island.append(box("Bridge", col, (11.0, 24.5, -36.0), (8.0, 3.0, 12.0), grey))
    island.append(box("BridgeGlass", col, (7.0, 24.5, -36.0), (0.2, 1.4, 11.0), deck))
    island.append(cylinder("Mast", col, (11.0, 26.0, -42.0), (11.0, 42.0, -42.0), 0.5, 0.25, grey, verts=8))
    island.append(box("Radar", col, (11.0, 35.0, -42.0), (6.0, 0.4, 1.5), grey))
    island.append(sphere("Beacon", col, (11.0, 42.3, -42.0), 0.6, red))
    island.append(box("Stack", col, (11.0, 25.0, -46.0), (5.0, 6.0, 6.0), deck))
    s = join(island, "SternHalf")
    s.location = G(4, -1.5, 8)
    s.rotation_euler = (math.radians(5), math.radians(-8), math.radians(-11))
    pieces.append(s)
    # Torn ends: jagged girders sticking out of the break.
    girders = []
    for k in range(9):
        x = -12 + k * 3.0
        girders.append(box("Girder", col, (x, 2.0 + (k % 3), 1.5 + (k % 2) * 2.0), (0.5, 0.5, 8.0 + (k % 4) * 2.0), rust,
            rot=(0.3 * ((k % 3) - 1), 0.2 * ((k % 2) * 2 - 1), 0)))
    pieces.append(join(girders, "Girders"))
    join(pieces, "Carrier")
    return col


# ---------------------------------------------------------------- gothic cathedral
def build_cathedral():
    col = fresh_collection("Cathedral")
    stone = material("BlackStone", (0.18, 0.17, 0.17), 0.85, 0.0)
    roof = material("Lead", (0.12, 0.13, 0.14), 0.6, 0.5)
    glow = material("CandleGlass", (0.9, 0.4, 0.15), 0.5, 0.0, emit=(1.0, 0.45, 0.15), emit_strength=2.5)
    rose = material("RoseGlass", (0.8, 0.1, 0.08), 0.4, 0.0, emit=(1.0, 0.12, 0.06), emit_strength=3.0)
    parts = []
    L, W, H = 70.0, 22.0, 30.0
    parts.append(box("Nave", col, (0, H / 2, 0), (W, H, L), stone))
    # Steep pitched roof: a prism.
    parts.append(poly_mesh("Roof", col, [(-W / 2 - 1, H, -L / 2), (W / 2 + 1, H, -L / 2), (0, H + 16, -L / 2),
        (-W / 2 - 1, H, L / 2), (W / 2 + 1, H, L / 2), (0, H + 16, L / 2)],
        [(0, 1, 2), (3, 5, 4), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)], roof))
    # Side aisles, lower.
    for side in (-1, 1):
        parts.append(box("Aisle", col, (side * (W / 2 + 5), 9, 0), (10, 18, L - 6), stone))
        # Flying buttresses: piers out at the aisle edge with a strut up to the nave wall.
        for k in range(7):
            z = -L / 2 + 8 + k * 9.0
            parts.append(box("Pier", col, (side * (W / 2 + 11), 13, z), (2.2, 26, 2.2), stone))
            parts.append(cylinder("Pinnacle", col, (side * (W / 2 + 11), 26, z), (side * (W / 2 + 11), 31, z), 1.0, 0.0, stone, verts=6))
            parts.append(box("Strut", col, (side * (W / 2 + 6), 22, z), (11.5, 1.2, 1.4), stone, rot=(0, 0, side * 0.55)))
            # Tall pointed windows (a box with a pyramid cap), faintly lit.
            parts.append(box("Window", col, (side * (W / 2 + 0.05), 20, z + 4.5), (0.2, 9, 2.6), glow))
            parts.append(poly_mesh("Arch", col, [(side * (W / 2 + 0.1), 24.5, z + 3.2), (side * (W / 2 + 0.1), 24.5, z + 5.8), (side * (W / 2 + 0.1), 27.0, z + 4.5)],
                [(0, 1, 2)], glow))
    # West front: two towers with spires and a rose window between them.
    for side in (-1, 1):
        x = side * (W / 2 + 2)
        parts.append(box("Tower", col, (x, 26, -L / 2 - 4), (11, 52, 11), stone))
        parts.append(cylinder("Spire", col, (x, 52, -L / 2 - 4), (x, 84, -L / 2 - 4), 6.5, 0.0, roof, verts=8))
        for k in range(4):
            a = k * math.pi / 2 + math.pi / 4
            parts.append(cylinder("Spike", col, (x + math.cos(a) * 5.5, 52, -L / 2 - 4 + math.sin(a) * 5.5),
                (x + math.cos(a) * 5.5, 60, -L / 2 - 4 + math.sin(a) * 5.5), 0.7, 0.0, stone, verts=5))
        parts.append(box("Belfry", col, (x, 44, -L / 2 - 9.6), (5, 8, 0.3), glow))
    parts.append(cylinder("Rose", col, (0, 30, -L / 2 - 0.3), (0, 30, -L / 2 - 0.6), 6.0, 6.0, rose, verts=24))
    parts.append(box("Portal", col, (0, 7, -L / 2 - 0.4), (8, 14, 0.4), glow))
    # Apse at the east end.
    parts.append(cylinder("Apse", col, (0, 0, L / 2), (0, H, L / 2), W / 2, W / 2, stone, verts=12))
    parts.append(cylinder("ApseRoof", col, (0, H, L / 2), (0, H + 12, L / 2), W / 2 + 1, 0.0, roof, verts=12))
    join(parts, "Cathedral")
    return col


for build, name in ((build_ferris, "ferris.glb"), (build_carrier, "carrier.glb"), (build_cathedral, "cathedral.glb")):
    c = build()
    if os.environ.get("HARROW_EXPORT", "1") == "1":
        export_glb(c, name)
print("landmarks done")
