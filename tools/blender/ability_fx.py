"""Class ability effect meshes -> assets/models/ability_fx.glb

Shapes the game animates (scales, spins, fades) for the F-key powers; the
materials are replaced in game by additive glows, so only the shapes matter.
Godot coordinates.

  FX_Plume       rocket-boot flame: an outer flicker cone with a hot inner
                 core, nozzle at the origin, burning along -Z (1 m long)
  FX_Streak      a thin speed-line diamond along -Z (1 m)
  FX_Hex_Shell   Wraith cloak: a body-sized shell (r 0.5, 2.0 m tall) tiled
                 with separate hexagonal panels, gaps between them
  FX_Rune_Ring   Warden charge: a flat ring (r 1) with notched glyph
                 segments and an inner ring of rune marks, on the ground
  FX_Shock_Crown Warden repulse: a jagged ring of ice-like spikes (r 1)
                 that leaps up out of the ground
  FX_Slash       melee swing trail: a crescent blade of light (r 1, 150
                 degrees, in the XZ plane, thick in the middle, tapering)
  FX_Impact      melee impact flash: a flat, spiky starburst (r 1, XY plane,
                 facing +Z) with a hot core
All geometry is generated here, so it's free to use.
"""
import bpy, bmesh, math, os
from mathutils import Vector
exec(open(r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project\tools\blender\common.py").read())

FIRE = material("FxFire", (1.0, 0.5, 0.1), 0.5, 0.0, emit=(1.0, 0.5, 0.1), emit_strength=5.0)
CORE = material("FxCore", (1.0, 0.95, 0.8), 0.5, 0.0, emit=(1.0, 0.95, 0.8), emit_strength=8.0)
HEX = material("FxHex", (0.6, 0.5, 1.0), 0.3, 0.0, emit=(0.6, 0.5, 1.0), emit_strength=3.0)
RUNE = material("FxRune", (0.3, 0.9, 1.0), 0.3, 0.0, emit=(0.3, 0.9, 1.0), emit_strength=4.0)

col = fresh_collection("AbilityFX")


def plume():
    # Outer flame: a wavy-profiled cone; inner core: a short bright spike.
    secs = []
    for i in range(9):
        t = i / 8
        r = 0.11 * math.sin(math.pi * min(t * 1.15, 1.0)) ** 0.7 * (1.0 - t * 0.55) + 0.004
        wob = 0.012 * math.sin(t * 17.0)
        secs.append((-t * 1.0, r + wob, -(r + wob), r + wob))
    outer = loft("plume", col, secs, FIRE, ring=14, power=2.0)
    core_secs = []
    for i in range(6):
        t = i / 5
        r = 0.05 * (1.0 - t) ** 0.8 + 0.003
        core_secs.append((-t * 0.45, r, -r, r))
    core = loft("core", col, core_secs, CORE, ring=10, power=2.0)
    join([outer, core], "FX_Plume")


def streak():
    verts = [(0, 0, 0.0), (0.02, 0, -0.15), (0, 0.006, -0.15), (-0.02, 0, -0.15), (0, -0.006, -0.15), (0, 0, -1.0)]
    faces = [(0, 1, 2), (0, 2, 3), (0, 3, 4), (0, 4, 1), (5, 2, 1), (5, 3, 2), (5, 4, 3), (5, 1, 4)]
    poly_mesh("FX_Streak", col, [tuple(G(*v)) for v in verts], faces, FIRE)


def hex_shell():
    """Hexagon panels wrapped round a cylinder with a domed top."""
    parts = []
    r = 0.5
    rows = 11
    cols = 12
    h = 1.75
    for j in range(rows):
        y = 0.1 + j * (h / rows)
        for i in range(cols):
            a = (i + (0.5 if j % 2 else 0.0)) / cols * math.tau
            parts.append(_hex_panel(Vector((math.cos(a) * r, y, math.sin(a) * r)), Vector((math.cos(a), 0, math.sin(a))), 0.12))
    for ring_i, (el, n) in enumerate(((0.45, 10), (0.9, 6), (1.35, 1))):
        for i in range(n):
            a = (i + 0.5 * ring_i) / n * math.tau
            nrm = Vector((math.cos(a) * math.cos(el), math.sin(el), math.sin(a) * math.cos(el)))
            c = Vector((0, 1.85, 0)) + nrm * r
            parts.append(_hex_panel(c, nrm, 0.11))
    join(parts, "FX_Hex_Shell")


def _hex_panel(center, normal, size):
    """A flat hexagon (Godot centre / normal), thin, as its own object."""
    normal = normal.normalized()
    up = Vector((0, 1, 0)) if abs(normal.y) < 0.9 else Vector((1, 0, 0))
    u = normal.cross(up).normalized()
    v = normal.cross(u).normalized()
    bm = bmesh.new()
    ring = []
    for k in range(6):
        a = k / 6 * math.tau
        p = center + (u * math.cos(a) + v * math.sin(a)) * size
        ring.append(bm.verts.new(G(p.x, p.y, p.z)))
    bm.faces.new(ring)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return mesh_object("hex", bm, col, HEX)


def rune_ring():
    parts = []
    n = 24
    for k in range(n):
        if k % 6 == 5:
            continue # notches in the ring
        a0, a1 = k / n * math.tau, (k + 0.85) / n * math.tau
        parts.append(_arc_seg(0.88, 1.0, a0, a1, RUNE))
    for k in range(16): # rune marks: little bars and chevrons
        a = k / 16 * math.tau
        c = Vector((math.cos(a) * 0.72, 0.0, math.sin(a) * 0.72))
        parts.append(box("rune", col, tuple(c), (0.05, 0.01, 0.12 if k % 2 else 0.06), RUNE, rot=(0, -a, 0)))
        if k % 4 == 0:
            parts.append(box("rune2", col, tuple(c * 0.85), (0.1, 0.01, 0.03), RUNE, rot=(0, -a, 0)))
    for k in range(3): # inner tri-arc
        a0 = k / 3 * math.tau
        parts.append(_arc_seg(0.45, 0.5, a0, a0 + math.tau / 3 * 0.7, RUNE))
    join(parts, "FX_Rune_Ring")


def _arc_seg(r0, r1, a0, a1, m, steps=6):
    bm = bmesh.new()
    inner, outer = [], []
    for s in range(steps + 1):
        a = a0 + (a1 - a0) * s / steps
        inner.append(bm.verts.new(G(math.cos(a) * r0, 0.0, math.sin(a) * r0)))
        outer.append(bm.verts.new(G(math.cos(a) * r1, 0.0, math.sin(a) * r1)))
    for s in range(steps):
        bm.faces.new((inner[s], inner[s + 1], outer[s + 1], outer[s]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return mesh_object("arc", bm, col, m)


def shock_crown():
    parts = []
    n = 22
    for k in range(n):
        a = k / n * math.tau + (0.08 if k % 2 else 0.0)
        hgt = 0.35 + 0.35 * ((k * 7) % 5) / 4.0
        base = Vector((math.cos(a), 0.0, math.sin(a)))
        tip = base * 1.05 + Vector((0, hgt, 0))
        parts.append(cylinder("spike", col, tuple(base), tuple(tip), 0.07, 0.0, RUNE, verts=5))
    parts.append(_arc_seg(0.9, 1.05, 0.0, math.tau, RUNE, steps=48))
    join(parts, "FX_Shock_Crown")


def slash():
    bm = bmesh.new()
    n = 28
    inner, outer = [], []
    for k in range(n + 1):
        t = k / n
        a = math.radians(-75 + 150 * t)
        w = 0.04 + 0.22 * math.sin(math.pi * t) ** 1.3 # widest mid-swing
        inner.append(bm.verts.new(G(math.sin(a) * (1.0 - w), 0.0, -math.cos(a) * (1.0 - w))))
        outer.append(bm.verts.new(G(math.sin(a) * 1.0, 0.0, -math.cos(a) * 1.0)))
    for k in range(n):
        bm.faces.new((inner[k], inner[k + 1], outer[k + 1], outer[k]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh_object("FX_Slash", bm, col, CORE)


def impact():
    bm = bmesh.new()
    c = bm.verts.new(G(0, 0, 0))
    ring = []
    n = 14
    for k in range(n * 2):
        a = k / (n * 2) * math.tau
        r = (1.0 if k % 2 == 0 else 0.28) * (0.75 + 0.25 * ((k * 5) % 3) / 2.0 if k % 2 == 0 else 1.0)
        ring.append(bm.verts.new(G(math.cos(a) * r, math.sin(a) * r, 0)))
    for k in range(n * 2):
        bm.faces.new((c, ring[k], ring[(k + 1) % (n * 2)]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh_object("FX_Impact", bm, col, CORE)


plume()
streak()
slash()
impact()
hex_shell()
rune_ring()
shock_crown()
if os.environ.get("HARROW_EXPORT", "1") == "1":
    export_glb(col, "ability_fx.glb")
print("ability fx done", sorted(o.name for o in col.objects))
