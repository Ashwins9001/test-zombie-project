"""Rook's garage: the drivable rides for The Run -> assets/models/rides.glb

Four original vehicles besides the armoured carrier (vehicles.py), all in
Godot coordinates: origin on the ground under the middle, nose toward -Z.

  Scorcher_Body   a chopped, blown muscle car: a supercharger through the
                  bonnet, side pipes, a ram bar with spikes, a cage over the
                  back seat (4.9 m x 2.0 m)
  Vireo_Body      a low wedge sports coupe, 2+2: splitter, side intakes,
                  a big rear wing (4.5 m x 1.96 m)
  Mule_Body       an open utility jeep: flat bonnet, fold-down screen frame,
                  roll bar, spare wheel, flared arches (4.2 m x 1.9 m)
  Sandflea_Body   a tube-frame dune buggy: exposed engine, nose pan, cage
                  (3.6 m x 1.85 m)
  Ride_Wheel      road wheel (radius 0.36, centred on its axle, tyre along x)
  Ride_Wheel_Big  off-road wheel (radius 0.46, chunky tread)
  Cockpit_Dash    a driver's dashboard: binnacle with two dials, centre
                  console, mirror. Origin = the driver's eye; the dash sits
                  ahead and below it (truck.gd scales it to each cab).
  Cockpit_Wheel   steering wheel, pivot on the hub, facing the driver (+Z)
  Cockpit_Shifter gear lever, pivot at its boot

The cabins have no glass, only frames, so a first-person driver sees out.
Materials: Paint (swapped per vehicle in game), Trim, Chrome, Rubber, Seat,
Lamp, Tail, Glow, Dial. All geometry is generated here, so it's free to use.
"""
import bpy, bmesh, math, os
from mathutils import Vector
exec(open(r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project\tools\blender\common.py").read())

PAINT = material("Paint", (0.5, 0.18, 0.05), 0.4, 0.4)
TRIM = material("Trim", (0.05, 0.05, 0.055), 0.6, 0.2)
CHROME = material("Chrome", (0.75, 0.75, 0.78), 0.12, 1.0)
RUBBER = material("Rubber", (0.025, 0.025, 0.025), 0.9)
SEAT = material("Seat", (0.12, 0.08, 0.06), 0.75)
LAMP = material("Lamp", (0.95, 0.92, 0.8), 0.2, 0.0, emit=(1.0, 0.95, 0.8), emit_strength=3.0)
TAIL = material("Tail", (0.7, 0.04, 0.03), 0.3, 0.0, emit=(1.0, 0.05, 0.03), emit_strength=3.0)
GLOW = material("Glow", (0.2, 0.9, 1.0), 0.2, 0.0, emit=(0.2, 0.9, 1.0), emit_strength=4.0)
DIAL = material("Dial", (0.02, 0.025, 0.03), 0.3, 0.0, emit=(0.05, 0.2, 0.25), emit_strength=0.6)

col = fresh_collection("Rides")


def b(c, s, m, bev=0.02, rot=(0, 0, 0)):
    return box("p", col, c, s, m, bevel=bev, rot=rot)


def cyl(a, c, r, m, r2=None, v=12):
    return cylinder("c", col, a, c, r, r2, m, verts=v)


def tube(a, c, r=0.035, m=None):
    return cylinder("t", col, a, c, r, None, m or TRIM, verts=8)


def seat(p, x, z, y=0.42, m=SEAT):
    p.append(b((x, y, z), (0.52, 0.14, 0.52), m, 0.04))
    p.append(b((x, y + 0.38, z + 0.3), (0.5, 0.7, 0.12), m, 0.04, rot=(-0.18, 0, 0)))
    p.append(b((x, y + 0.82, z + 0.36), (0.3, 0.2, 0.1), m, 0.03))


def pillar(p, a, c, w=0.07, m=None):
    """A window frame member from point a to point c."""
    p.append(cylinder("pl", col, a, c, w * 0.55, None, m or PAINT, verts=8))


def cut_arches(ob, zs, r, y):
    """Cut round wheel arches through a body part (wheels sit in them)."""
    cutters = []
    for z in zs:
        c = cylinder("cut", col, (-1.6, y, z), (1.6, y, z), r, None, TRIM, verts=28)
        boolean(ob, c)
        cutters.append(c)
    apply_all(ob)
    for c in cutters:
        bpy.data.objects.remove(c, do_unlink=True)
    return ob


def cut_cabin(ob, z0, z1, hw, y):
    """Hollow the cabin out of a solid body part: a tub you sit down in,
    leaving the outer skin as door walls (truck.gd's eye sits in it)."""
    c = box("cabcut", col, (0, y + 1.0, (z0 + z1) * 0.5), (hw * 2.0, 2.0, z1 - z0), TRIM)
    boolean(ob, c)
    apply_all(ob)
    bpy.data.objects.remove(c, do_unlink=True)
    return ob


def door_cards(p, hw, z0, z1, y0, y1):
    """Inner door panels and a sill along each side of an open cabin."""
    for sx in (-1, 1):
        p.append(b((sx * (hw - 0.02), (y0 + y1) * 0.5, (z0 + z1) * 0.5), (0.03, y1 - y0, z1 - z0), SEAT, 0.01))
        p.append(b((sx * (hw - 0.04), y1 - 0.04, (z0 + z1) * 0.5), (0.08, 0.05, z1 - z0), TRIM, 0.01)) # armrest / sill
        p.append(b((sx * (hw - 0.05), y0 + 0.2, z0 + 0.35), (0.03, 0.05, 0.14), CHROME, 0.005)) # door pull


def arch_trim(p, x, z, r, y, w=0.06):
    """A dark flare round the top half of a wheel arch."""
    n = 10
    for k in range(n):
        a0, a1 = math.pi * k / n, math.pi * (k + 1) / n
        p.append(cylinder("fl", col, (x, y + math.sin(a0) * r, z + math.cos(a0) * r), (x, y + math.sin(a1) * r, z + math.cos(a1) * r), w * 0.5, None, TRIM, verts=6))


def arches(p, xs, z, r, m):
    for x in xs:
        p.append(cyl((x - 0.13, 0.0, z), (x + 0.13, 0.0, z), r, m, v=20))


# ---------------------------------------------------------------- Scorcher
def scorcher():
    p = []
    hw = 1.0
    lower = loft("lower", col, [(-2.45, hw - 0.1, 0.32, 0.7), (-2.3, hw, 0.3, 0.74), (2.2, hw, 0.3, 0.76), (2.45, hw - 0.08, 0.34, 0.72)], PAINT, ring=16, power=7.0)
    p.append(cut_cabin(cut_arches(lower, (-1.55, 1.5), 0.48, 0.4), -0.42, 1.6, hw - 0.1, 0.46))
    # The deck above the beltline: bonnet and boot, slightly tucked in.
    deck = loft("deck", col, [(-2.42, hw - 0.14, 0.66, 0.84), (-2.2, hw - 0.05, 0.66, 0.92), (2.2, hw - 0.05, 0.66, 0.94), (2.42, hw - 0.12, 0.66, 0.86)], PAINT, ring=16, power=6.0)
    p.append(cut_cabin(cut_arches(deck, (-1.55, 1.5), 0.48, 0.4), -0.42, 1.6, hw - 0.12, 0.46))
    door_cards(p, hw - 0.1, -0.4, 1.58, 0.48, 0.9)
    for sx in (-1, 1):
        p.append(b((sx * (hw + 0.005), 0.71, 0.0), (0.02, 0.03, 4.5), CHROME, 0.005)) # beltline
        for z in (-1.55, 1.5):
            arch_trim(p, sx * (hw - 0.02), z, 0.5, 0.4, 0.07)
    # Long bonnet with a raised power bulge.
    p.append(loft("bulge", col, [(-2.1, 0.42, 0.86, 0.98), (-0.75, 0.46, 0.86, 1.0)], PAINT, ring=12, power=4.0))
    # Supercharger: a blower case, twin intake stacks and a scoop.
    p.append(b((0, 1.08, -1.35), (0.48, 0.2, 0.55), CHROME, 0.04))
    for x in (-0.12, 0.12):
        p.append(cyl((x, 1.18, -1.45), (x, 1.42, -1.45), 0.08, CHROME, v=16))
        p.append(cyl((x, 1.41, -1.45), (x, 1.44, -1.45), 0.095, TRIM, v=16))
    p.append(b((0, 1.3, -1.2), (0.42, 0.12, 0.28), TRIM, 0.03, rot=(-0.15, 0, 0)))
    # Chopped cabin: a low roof on thin pillars (no glass).
    p.append(b((0, 1.56, 0.5), (1.6, 0.06, 1.0), PAINT, 0.03))
    for sx in (-1, 1):
        pillar(p, (sx * 0.88, 0.92, -0.45), (sx * 0.8, 1.54, 0.0), 0.05)
        pillar(p, (sx * 0.86, 0.92, 1.0), (sx * 0.8, 1.54, 0.98), 0.05)
        pillar(p, (sx * 0.88, 0.92, 1.5), (sx * 0.8, 1.54, 1.0), 0.08)
    p.append(b((0, 0.94, -0.48), (1.72, 0.05, 0.08), TRIM, 0.01)) # screen sill
    # Ram bar with spikes, bumper, grille, lamps.
    p.append(b((0, 0.55, -2.55), (2.0, 0.18, 0.16), TRIM, 0.03))
    for x in (-0.75, -0.25, 0.25, 0.75):
        p.append(cyl((x, 0.55, -2.62), (x, 0.55, -2.92), 0.05, CHROME, r2=0.005, v=8))
    p.append(b((0, 0.72, -2.45), (1.5, 0.18, 0.05), TRIM, 0.01))
    for x in (-0.72, 0.72):
        p.append(cyl((x, 0.75, -2.44), (x, 0.75, -2.48), 0.09, LAMP, v=16))
    # Side pipes, arches, rear spoiler lip, tail lights, a spare on the deck.
    for sx in (-1, 1):
        p.append(cyl((sx * 1.04, 0.36, -0.9), (sx * 1.04, 0.36, 1.2), 0.065, CHROME, v=12))
        for k in range(4):
            p.append(cyl((sx * 1.0, 0.36, -0.75 + k * 0.08), (sx * 1.08, 0.36, -0.75 + k * 0.08), 0.03, TRIM, v=8))
        p.append(b((sx * 0.75, 0.78, 2.45), (0.42, 0.08, 0.04), TAIL, 0.01))
    p.append(b((0, 0.98, 2.25), (1.9, 0.05, 0.3), TRIM, 0.01, rot=(0.15, 0, 0)))
    p.append(cyl((0, 1.0, 1.85), (0, 1.22, 1.85), 0.34, RUBBER, v=20))
    # Roll cage behind the seats.
    for sx in (-1, 1):
        p.append(tube((sx * 0.7, 0.9, 1.3), (sx * 0.7, 1.52, 1.3), 0.03))
    p.append(tube((-0.7, 1.52, 1.3), (0.7, 1.52, 1.3), 0.03))
    # Cabin floor and seats (front two, rear bench as two).
    p.append(b((0, 0.47, 0.6), (1.74, 0.04, 2.0), TRIM, 0.01))
    p.append(b((0, 0.62, 0.55), (0.24, 0.26, 1.3), TRIM, 0.03)) # transmission tunnel
    for x in (-0.45, 0.45):
        seat(p, x, 0.15, 0.56)
        seat(p, x, 1.05, 0.6)
    join(p, "Scorcher_Body")


# ---------------------------------------------------------------- Vireo GT
def vireo():
    p = []
    hw = 0.98
    lower = loft("lower", col, [(-2.25, 0.8, 0.22, 0.5), (-2.0, hw - 0.04, 0.2, 0.68), (-0.4, hw, 0.2, 0.82), (1.6, hw, 0.22, 0.88), (2.25, hw - 0.12, 0.3, 0.86)], PAINT, ring=18, power=3.2)
    p.append(cut_cabin(cut_arches(lower, (-1.45, 1.4), 0.42, 0.36), -0.55, 1.5, hw - 0.1, 0.4))
    door_cards(p, hw - 0.1, -0.53, 1.48, 0.42, 0.82)
    for sx in (-1, 1):
        for z in (-1.45, 1.4):
            arch_trim(p, sx * (hw - 0.03), z, 0.43, 0.36, 0.05)
    p.append(b((0, 0.2, -2.25), (1.7, 0.04, 0.3), TRIM, 0.01)) # splitter
    # Low cabin on thin frames, sloping roof.
    p.append(b((0, 1.4, 0.4), (1.36, 0.05, 0.95), PAINT, 0.03, rot=(-0.06, 0, 0)))
    for sx in (-1, 1):
        pillar(p, (sx * 0.88, 0.82, -0.6), (sx * 0.7, 1.4, -0.06), 0.05)
        pillar(p, (sx * 0.88, 0.85, 1.45), (sx * 0.7, 1.38, 0.86), 0.08)
        p.append(b((sx * 0.96, 0.58, 0.85), (0.06, 0.22, 0.6), TRIM, 0.02)) # side intake
        p.append(b((sx * 0.62, 0.72, 2.24), (0.5, 0.06, 0.04), TAIL, 0.01))
        p.append(b((sx * 0.66, 0.62, -2.18), (0.42, 0.05, 0.08), LAMP, 0.01, rot=(0, sx * 0.25, 0)))
        p.append(b((sx * 0.55, 1.08, 2.05), (0.05, 0.3, 0.12), TRIM, 0.01)) # wing posts
    p.append(b((0, 1.25, 2.1), (1.9, 0.04, 0.32), TRIM, 0.01, rot=(0.12, 0, 0))) # rear wing
    p.append(b((0, 0.3, 2.2), (1.4, 0.12, 0.2), TRIM, 0.02)) # diffuser
    for x in (-0.25, 0.25):
        p.append(cyl((x, 0.34, 2.2), (x, 0.34, 2.34), 0.05, CHROME, v=12))
    p.append(b((0, 0.41, 0.45), (1.7, 0.04, 1.9), TRIM, 0.01))
    p.append(b((0, 0.55, 0.45), (0.24, 0.24, 1.3), TRIM, 0.03)) # tunnel
    for x in (-0.42, 0.42):
        seat(p, x, 0.2, 0.48)
        seat(p, x, 1.05, 0.52)
    join(p, "Vireo_Body")


# ---------------------------------------------------------------- Mule
def mule():
    p = []
    hw = 0.92
    p.append(cut_arches(b((0, 0.75, -1.35), (1.7, 0.38, 1.45), PAINT, 0.05), (-1.35,), 0.5, 0.41)) # bonnet / engine bay
    tub = cut_arches(b((0, 0.62, 0.55), (1.84, 0.4, 2.6), PAINT, 0.05), (1.3,), 0.5, 0.41)
    p.append(cut_cabin(tub, -0.6, 1.8, 0.82, 0.5)) # an open tub to sit in
    p.append(b((0, 0.51, 0.6), (1.62, 0.03, 2.38), TRIM, 0.0)) # tub floor
    door_cards(p, 0.84, -0.58, 1.78, 0.52, 0.82)
    for sx in (-1, 1):
        for z in (-1.35, 1.3):
            arch_trim(p, sx * 0.9, z, 0.52, 0.41, 0.12) # flared arches
        p.append(b((sx * 0.6, 0.62, -2.08), (0.22, 0.14, 0.04), LAMP, 0.01))
        p.append(b((sx * 0.8, 0.7, 1.86), (0.12, 0.2, 0.04), TAIL, 0.01))
    for k in range(7):
        p.append(b((-0.42 + k * 0.14, 0.75, -2.08), (0.05, 0.3, 0.03), TRIM, 0.005)) # grille slots
    p.append(b((0, 0.42, -2.15), (1.9, 0.12, 0.14), TRIM, 0.02)) # bumper
    # Fold-down windscreen: a frame only.
    for sx in (-1, 1):
        pillar(p, (sx * 0.8, 0.95, -0.62), (sx * 0.8, 1.68, -0.48), 0.05, TRIM)
    p.append(tube((-0.8, 1.68, -0.48), (0.8, 1.68, -0.48), 0.03))
    # Roll bar and a spare wheel on the back.
    for sx in (-1, 1):
        p.append(tube((sx * 0.8, 0.85, 0.75), (sx * 0.8, 1.75, 0.75), 0.045))
    p.append(tube((-0.8, 1.75, 0.75), (0.8, 1.75, 0.75), 0.045))
    p.append(tube((-0.8, 1.75, 0.75), (0.8, 0.85, 1.75), 0.035))
    p.append(cyl((0, 0.95, 1.9), (0, 0.95, 2.12), 0.38, RUBBER, v=20))
    p.append(cyl((0, 0.95, 2.11), (0, 0.95, 2.14), 0.2, TRIM, v=12))
    for x in (-0.45, 0.45):
        seat(p, x, -0.1, 0.6)
        seat(p, x, 1.0, 0.64)
    join(p, "Mule_Body")


# ---------------------------------------------------------------- Sandflea
def sandflea():
    p = []
    # Floor pan and a nose pan.
    p.append(b((0, 0.5, 0.1), (1.3, 0.05, 2.4), TRIM, 0.01))
    p.append(b((0, 0.62, -1.45), (1.1, 0.2, 0.7), PAINT, 0.04, rot=(0.25, 0, 0)))
    # Tube frame: a cage of rails.
    pts = {}
    for sx in (-1, 1):
        lo_f, lo_r = (sx * 0.62, 0.5, -1.25), (sx * 0.62, 0.5, 1.45)
        top_f, top_r = (sx * 0.55, 1.55, -0.35), (sx * 0.55, 1.6, 1.0)
        p.append(tube(lo_f, lo_r))
        p.append(tube(lo_f, top_f))
        p.append(tube(top_f, top_r))
        p.append(tube((sx * 0.62, 0.5, 0.45), top_r))
        p.append(tube(top_r, (sx * 0.62, 0.5, 1.45)))
        p.append(tube((sx * 0.62, 0.5, -1.25), (sx * 0.45, 0.62, -1.8))) # nose rails
        p.append(b((sx * 0.62, 0.7, -1.72), (0.12, 0.12, 0.04), LAMP, 0.01))
        p.append(b((sx * 0.55, 0.85, 1.55), (0.1, 0.1, 0.04), TAIL, 0.01))
        pts[sx] = (top_f, top_r)
    for (a, c) in ((pts[-1][0], pts[1][0]), (pts[-1][1], pts[1][1])):
        p.append(tube(a, c))
    p.append(tube((-0.45, 0.62, -1.8), (0.45, 0.62, -1.8)))
    # Exposed engine at the back with exhausts.
    p.append(b((0, 0.75, 1.2), (0.75, 0.42, 0.55), TRIM, 0.04))
    p.append(b((0, 1.0, 1.2), (0.55, 0.12, 0.42), CHROME, 0.03))
    for x in (-0.2, 0.2):
        p.append(cyl((x, 0.85, 1.45), (x, 1.15, 1.75), 0.05, CHROME, v=10))
    p.append(b((0, 1.32, -0.2), (0.8, 0.08, 0.06), GLOW, 0.01)) # light bar on the cage
    for x in (-0.38, 0.38):
        seat(p, x, -0.15, 0.55)
    for x in (-0.38, 0.38):
        seat(p, x, 0.65, 0.6)
    join(p, "Sandflea_Body")


# ---------------------------------------------------------------- wheels
def wheels():
    w = [cyl((-0.13, 0, 0), (0.13, 0, 0), 0.36, RUBBER, v=28),
        cyl((0.12, 0, 0), (0.14, 0, 0), 0.25, CHROME, v=20),
        cyl((0.135, 0, 0), (0.155, 0, 0), 0.07, TRIM, v=12)]
    for k in range(5):
        a = k / 5 * math.tau
        w.append(b((0.14, math.sin(a) * 0.13, math.cos(a) * 0.13), (0.02, 0.05, 0.2), CHROME, 0.005, rot=(-a, 0, 0)))
    join(w, "Ride_Wheel")
    w = [cyl((-0.18, 0, 0), (0.18, 0, 0), 0.46, RUBBER, v=28),
        cyl((0.17, 0, 0), (0.2, 0, 0), 0.26, TRIM, v=8),
        cyl((0.19, 0, 0), (0.22, 0, 0), 0.08, CHROME, v=12)]
    for k in range(14):
        a = k / 14 * math.tau
        w.append(b((0, math.sin(a) * 0.46, math.cos(a) * 0.46), (0.38, 0.07, 0.1), RUBBER, 0.01, rot=(-a, 0, 0)))
    join(w, "Ride_Wheel_Big")


# ---------------------------------------------------------------- cockpit
def cockpit():
    """Relative to the driver's eye (0, 0, 0), looking down -Z."""
    p = []
    # Dash top: a padded shelf across the cab, a binnacle over the dials.
    p.append(loft("dash", col, [(-0.62, 0.75, -0.42, -0.3), (-0.48, 0.75, -0.5, -0.28)], TRIM, ring=12, power=4.0))
    p.append(loft("binnacle", col, [(-0.6, 0.2, -0.3, -0.2), (-0.5, 0.22, -0.31, -0.19)], TRIM, ring=12, power=2.5))
    for x in (-0.085, 0.085):
        p.append(cyl((x, -0.255, -0.555), (x, -0.255, -0.545), 0.068, DIAL, v=24))
        p.append(cyl((x, -0.255, -0.56), (x, -0.255, -0.553), 0.074, CHROME, v=24))
    # Centre stack: a screen, vents, then the console with the shifter boot.
    p.append(b((0.42, -0.34, -0.56), (0.24, 0.16, 0.04), TRIM, 0.01, rot=(0.2, 0, 0)))
    p.append(b((0.42, -0.34, -0.538), (0.2, 0.12, 0.01), GLOW, 0.0, rot=(0.2, 0, 0)))
    p.append(b((0.42, -0.6, -0.3), (0.26, 0.12, 0.55), TRIM, 0.03))
    p.append(cyl((0.42, -0.535, -0.22), (0.42, -0.52, -0.22), 0.06, RUBBER, v=16))
    # Rear-view mirror.
    p.append(b((0.38, 0.2, -0.6), (0.24, 0.07, 0.02), TRIM, 0.01))
    p.append(b((0.38, 0.2, -0.588), (0.21, 0.055, 0.005), CHROME, 0.0))
    p.append(tube((0.38, 0.24, -0.6), (0.38, 0.32, -0.62), 0.008))
    join(p, "Cockpit_Dash")
    # Steering wheel: rim, three spokes and a hub, facing +Z.
    w = []
    for k in range(40):
        a0, a1 = k / 40 * math.tau, (k + 1) / 40 * math.tau
        w.append(cyl((math.cos(a0) * 0.19, math.sin(a0) * 0.19, 0), (math.cos(a1) * 0.19, math.sin(a1) * 0.19, 0), 0.018, RUBBER, v=8))
    for a in (math.pi * 0.0, math.pi, math.pi * 1.5):
        w.append(b((math.cos(a) * 0.1, math.sin(a) * 0.1, 0.005), (0.18 if abs(math.sin(a)) < 0.5 else 0.035, 0.035 if abs(math.sin(a)) < 0.5 else 0.18, 0.015), TRIM, 0.005))
    w.append(cyl((0, 0, -0.01), (0, 0, 0.03), 0.055, TRIM, v=20))
    w.append(cyl((0, 0, 0.029), (0, 0, 0.032), 0.03, GLOW, v=16))
    w.append(b((0, 0.19, 0.0), (0.03, 0.02, 0.04), GLOW, 0.005)) # top marker so you can see it turn
    join(w, "Cockpit_Wheel")
    s = [cyl((0, 0, 0), (0, 0.16, 0.02), 0.012, CHROME, v=10)]
    s.append(sphere("knob", col, (0, 0.18, 0.025), 0.03, TRIM, segs=12))
    join(s, "Cockpit_Shifter")


scorcher()
vireo()
mule()
sandflea()
wheels()
cockpit()
if os.environ.get("HARROW_EXPORT", "1") == "1":
    export_glb(col, "rides.glb")
print("rides done", sorted(o.name for o in col.objects))
