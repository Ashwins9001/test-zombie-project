"""First-person weapons and hands -> assets/models/weapons.glb

Every gun is modelled in the SAME local space view_model.gd uses (Godot
coordinates, barrel along -z, origin on the receiver), so the hands, muzzle
and sight heights in view_model.gd still line up. Moving parts are separate
objects named "<weapon>__<part>" with their origin on the part's pivot, so the
reload / inspect animations can slide a slide, drop a magazine, work a bolt or
swing a revolver cylinder out:

  pistol, pistol__slide, pistol__mag
  revolver, revolver__cylinder, revolver__hammer
  smg, smg__mag, smg__bolt
  shotgun, shotgun__pump          auto_shotgun, auto_shotgun__pump, auto_shotgun__bolt
  rifle, rifle__mag, rifle__charge
  sniper, sniper__bolt, sniper__mag
  rocket, rocket__warhead
  knife                           (quick melee)
  Hand_Grip, Hand_Support, Hand_Point, Bracer   (first-person gloves)
  shell_12g, speedloader          (carried in the left hand during reloads)

Material names matter: GunMetal / Polymer / Wood / Steel are swapped in game
for the project's textured materials; Glove, Rubber, Brass, Olive, Lens and
Dot (the red-dot / optic glow) are kept as exported.
All geometry is generated here, so it's free to use.
"""
import bpy, bmesh, math, os
from mathutils import Vector
exec(open(r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project\tools\blender\common.py").read())

METAL = material("GunMetal", (0.11, 0.115, 0.12), 0.42, 0.85)
POLY = material("Polymer", (0.07, 0.07, 0.07), 0.75, 0.0)
WOOD = material("Wood", (0.36, 0.2, 0.1), 0.55, 0.0)
STEEL = material("Steel", (0.5, 0.5, 0.52), 0.28, 1.0)
OLIVE = material("Olive", (0.2, 0.23, 0.14), 0.7, 0.1)
BRASS = material("Brass", (0.75, 0.55, 0.2), 0.3, 1.0)
RUBBER = material("Rubber", (0.03, 0.03, 0.03), 0.9, 0.0)
GLOVE = material("Glove", (0.05, 0.048, 0.045), 0.7, 0.0)
PAD = material("GlovePad", (0.16, 0.17, 0.15), 0.6, 0.2)
LENS = material("Lens", (0.05, 0.12, 0.1), 0.05, 0.6)
DOT = material("Dot", (1.0, 0.1, 0.06), 0.3, 0.0, emit=(1.0, 0.12, 0.06), emit_strength=8.0)
SCREEN = material("Screen", (0.2, 0.9, 0.8), 0.3, 0.0, emit=(0.25, 1.0, 0.85), emit_strength=3.0)

col = fresh_collection("Weapons")


def rbox(c, s, m, bev=0.002, rot=(0, 0, 0)):
    return box("p", col, c, s, m, bevel=bev, rot=rot)


def rcyl(a, b, r, m, r2=None, v=16):
    return cylinder("c", col, a, b, r, r2, m, verts=v)


def finish(parts, name, pivot=(0, 0, 0)):
    """Join parts into one object with its origin on `pivot` (Godot coords)."""
    ob = join(parts, name)
    cur = bpy.context.scene.cursor.location.copy()
    bpy.context.scene.cursor.location = G(*pivot)
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    bpy.context.scene.cursor.location = cur
    smooth_by_angle(ob, 40.0)
    return ob


def rail(z0, z1, y, w=0.022, m=None):
    """Picatinny rail: a base strip with teeth every 1 cm."""
    m = m or METAL
    ps = [rbox((0, y, (z0 + z1) / 2), (w, 0.006, abs(z1 - z0)), m, 0.001)]
    n = int(abs(z1 - z0) / 0.01)
    for i in range(n):
        z = min(z0, z1) + 0.005 + i * 0.01
        ps.append(rbox((0, y + 0.005, z), (w, 0.004, 0.005), m, 0.0005))
    return ps


def irons(name, front_z, front_base, rear_z, rear_base, axis):
    """Flip-up iron sights as "<name>__irons": a front post with protective
    ears and a rear ghost-ring aperture, both centred on the sight axis y =
    `axis` (view_model.gd aims down that line). Hidden when an optic is fitted."""
    ps = []
    # Front: base block, post up to the axis, two ears either side.
    ps.append(rbox((0, front_base + 0.006, front_z), (0.02, 0.012, 0.016), METAL, 0.002))
    ps.append(rbox((0, (front_base + axis) / 2 + 0.003, front_z), (0.0035, axis - front_base, 0.004), STEEL, 0.0))
    for sx in (-1, 1):
        ps.append(rbox((sx * 0.009, (front_base + axis) / 2 + 0.006, front_z), (0.003, axis - front_base + 0.01, 0.012), METAL, 0.001))
    # Rear: base block, a square aperture ring (hole 6 mm) and its ears.
    ps.append(rbox((0, rear_base + 0.005, rear_z), (0.022, 0.01, 0.02), METAL, 0.002))
    hole, t = 0.006, 0.0035
    ps.append(rbox((0, axis + hole / 2 + t / 2, rear_z), (hole + 2 * t, t, 0.006), STEEL, 0.0))
    ps.append(rbox((0, axis - hole / 2 - t / 2, rear_z), (hole + 2 * t, t, 0.006), STEEL, 0.0))
    for sx in (-1, 1):
        ps.append(rbox((sx * (hole / 2 + t / 2), axis, rear_z), (t, hole, 0.006), STEEL, 0.0))
        ps.append(rbox((sx * 0.011, (rear_base + axis) / 2 + 0.004, rear_z), (0.003, axis - rear_base + 0.012, 0.016), METAL, 0.001))
    ps.append(rbox((0, (rear_base + axis - hole / 2 - t) / 2 + 0.003, rear_z), (0.006, max(axis - hole / 2 - t - rear_base - 0.006, 0.002), 0.006), METAL, 0.0))
    return finish(ps, name + "__irons")


def build_attachments():
    """Shared attachments, mounted by view_model.gd at each gun's mount points.
    att_reddot / att_holo: origin at the bottom of the mount, sight axis 0.026 /
    0.03 above it. att_silencer: origin at its back end, runs along -z.
    att_launcher: origin at the top of its rail clamp, tube below and forward."""
    # Red dot: a short tube with a tinted lens and an emitter.
    def open_tube(a, b, r, t, m):
        """A hollow tube (outer and inner wall, no end caps) you can look through."""
        outer = cylinder("c", col, a, b, r, None, m, verts=24, cap=False)
        inner = cylinder("c", col, a, b, r - t, None, m, verts=24, cap=False)
        inner.data.flip_normals()
        return [outer, inner]
    rd = [rbox((0, 0.006, 0), (0.026, 0.012, 0.05), METAL, 0.003)]
    rd += open_tube((0, 0.026, -0.022), (0, 0.026, 0.022), 0.017, 0.003, METAL)
    rd += [
        rcyl((0, 0.026, -0.0225), (0, 0.026, -0.0215), 0.014, LENS, v=24), # front glass (the dot is added in game)
        rcyl((0.017, 0.026, 0.0), (0.024, 0.026, 0.0), 0.006, METAL, v=10)]
    finish(rd, "att_reddot")
    # Holographic: a squared hood around a flat window, battery box below.
    ho = [rbox((0, 0.007, 0.0), (0.03, 0.014, 0.07), METAL, 0.003),
        rbox((0, 0.026, 0.012), (0.034, 0.004, 0.045), METAL, 0.002),
        rbox((0, 0.046, 0.012), (0.034, 0.004, 0.045), METAL, 0.002)]
    for sx in (-1, 1):
        ho.append(rbox((sx * 0.0165, 0.036, 0.012), (0.004, 0.024, 0.045), METAL, 0.002))
    ho.append(rbox((0, 0.036, -0.008), (0.03, 0.017, 0.002), LENS, 0.0))
    ring_bm = bmesh.new()
    bmesh.ops.create_circle(ring_bm, segments=24, radius=0.006)
    for k in range(4):  # the reticle: a ring of dots and a centre dot
        a = k * math.pi / 2
        ho.append(rbox((math.cos(a) * 0.006, 0.03 + math.sin(a) * 0.006, -0.009), (0.0012, 0.0012, 0.001), DOT, 0.0))
    ho.append(rbox((0, 0.03, -0.009), (0.0012, 0.0012, 0.001), DOT, 0.0))
    ring_bm.free()
    finish(ho, "att_holo")
    # Suppressor: a long can with baffle rings.
    sp = [rcyl((0, 0, 0), (0, 0, -0.17), 0.019, METAL, v=24)]
    for k in range(5):
        sp.append(rcyl((0, 0, -0.025 - k * 0.03), (0, 0, -0.03 - k * 0.03), 0.0195, RUBBER, v=24))
    sp.append(rcyl((0, 0, -0.17), (0, 0, -0.175), 0.008, RUBBER, v=12))
    finish(sp, "att_silencer")
    # Underbarrel grenade launcher: clamp, a fat 40 mm tube, a trigger housing.
    gl = [rbox((0, -0.008, -0.06), (0.03, 0.016, 0.13), METAL, 0.003),
        rcyl((0, -0.04, 0.0), (0, -0.04, -0.21), 0.024, OLIVE, v=24),
        rcyl((0, -0.04, -0.211), (0, -0.04, -0.213), 0.019, RUBBER, v=24),
        rbox((0, -0.07, 0.01), (0.02, 0.04, 0.03), METAL, 0.004),
        rbox((0.026, -0.04, -0.1), (0.004, 0.012, 0.05), HAZARD, 0.0)]
    finish(gl, "att_launcher")


def grip(center, size, m, tilt):
    """Pistol grip with finger grooves and stippling bands."""
    ps = [rbox(center, size, m, 0.006, rot=(tilt, 0, 0))]
    for k in range(3):
        y = center[1] + size[1] * (0.25 - k * 0.22)
        z = center[2] - size[2] * 0.5 - 0.002 + math.sin(tilt) * (y - center[1])
        ps.append(sphere("groove", col, (0, y, z), size[0] * 0.45, m, scale=(1.05, 0.55, 0.4), segs=10))
    return ps


def trigger_guard(z_front, z_back, y_top, y_bot, m):
    ps = [rbox((0, y_bot, (z_front + z_back) / 2), (0.012, 0.005, abs(z_back - z_front)), m, 0.001)]
    ps.append(rbox((0, (y_top + y_bot) / 2, z_front), (0.012, abs(y_top - y_bot), 0.005), m, 0.001))
    ps.append(rbox((0, (y_top + y_bot) / 2 - 0.004, (z_front + z_back) / 2 + 0.004), (0.004, 0.018, 0.006), STEEL, 0.001, rot=(0.35, 0, 0)))
    return ps


def serrations(x_half, y0, y1, z0, z1, n, m):
    ps = []
    for i in range(n):
        z = z0 + (z1 - z0) * i / max(n - 1, 1)
        for sx in (-1, 1):
            ps.append(rbox((sx * x_half, (y0 + y1) / 2, z), (0.002, abs(y1 - y0), 0.0025), m, 0.0))
    return ps


def mag_box(top, bottom, w, d, curve, m, base_m=None):
    """A (possibly curved) box magazine from `top` down to `bottom` (Godot points)."""
    secs = []
    n = 6
    for i in range(n + 1):
        t = i / n
        y = top[1] + (bottom[1] - top[1]) * t
        z = top[2] + (bottom[2] - top[2]) * t - curve * math.sin(math.pi * t * 0.5) * t
        secs.append((y, z))
    bm = bmesh.new()
    rings = []
    for (y, z) in secs:
        rings.append([bm.verts.new(G(sx * w / 2, y, z + sz * d / 2)) for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
    for a, b in zip(rings, rings[1:]):
        for k in range(4):
            bm.faces.new((a[k], a[(k + 1) % 4], b[(k + 1) % 4], b[k]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = mesh_object("mag", bm, col, m)
    add_bevel(ob, 0.002)
    ps = [ob]
    y, z = secs[-1]
    ps.append(rbox((0, y - 0.006, z), (w + 0.006, 0.012, d + 0.008), base_m or m, 0.003))
    return ps


# ---------------------------------------------------------------- pistol (VK-9)
def build_pistol():
    ps = []
    ps.append(rbox((0, -0.012, -0.05), (0.03, 0.026, 0.17), POLY, 0.004)) # frame / dust cover
    ps += rail(-0.13, -0.08, -0.028, 0.02, POLY)
    ps += trigger_guard(-0.045, 0.0, -0.025, -0.052, POLY)
    ps += grip((0, -0.07, 0.02), (0.031, 0.11, 0.045), POLY, 0.2)
    ps.append(rbox((0, -0.02, 0.045), (0.026, 0.03, 0.02), POLY, 0.004)) # beavertail
    ps.append(rbox((0.016, -0.02, -0.01), (0.004, 0.006, 0.012), STEEL, 0.001)) # slide stop
    finish(ps, "pistol")
    # Slide: serrated, ejection port, sights. Pivot at its rest position.
    s = [rbox((0, 0.016, -0.06), (0.034, 0.03, 0.2), METAL, 0.004)]
    s.append(rbox((0, 0.032, -0.06), (0.026, 0.006, 0.19), METAL, 0.003)) # rounded top
    s += serrations(0.0172, 0.006, 0.026, 0.0, 0.03, 7, METAL)
    s += serrations(0.0172, 0.006, 0.026, -0.15, -0.13, 4, METAL)
    s.append(rbox((0.0175, 0.022, -0.03), (0.003, 0.012, 0.04), STEEL, 0.001)) # ejection port (barrel hood)
    s.append(rbox((0, 0.038, -0.148), (0.005, 0.008, 0.008), STEEL, 0.001)) # front sight
    s.append(rbox((0, 0.04, -0.149), (0.0022, 0.0022, 0.002), DOT, 0.0)) # tritium dot
    for sx in (-1, 1):
        s.append(rbox((sx * 0.006, 0.039, 0.028), (0.006, 0.01, 0.008), STEEL, 0.001)) # rear sight notch
    s.append(rcyl((0, 0.012, -0.16), (0, 0.012, -0.162), 0.0065, RUBBER, v=12)) # muzzle hole
    finish(s, "pistol__slide")
    m = mag_box((0, -0.03, 0.02), (0, -0.125, 0.038), 0.024, 0.032, 0.0, METAL, POLY)
    finish(m, "pistol__mag", (0, -0.12, 0.035))


# ---------------------------------------------------------------- revolver
def build_revolver():
    ps = []
    ps.append(rcyl((0, 0.02, -0.06), (0, 0.02, -0.26), 0.012, STEEL, v=20)) # barrel
    ps.append(rbox((0, 0.03, -0.16), (0.012, 0.012, 0.2), STEEL, 0.003)) # vent rib
    ps.append(rbox((0, 0.004, -0.13), (0.016, 0.014, 0.13), STEEL, 0.003)) # ejector shroud
    ps.append(rbox((0, 0.04, -0.252), (0.005, 0.012, 0.012), STEEL, 0.001)) # front blade
    ps.append(rbox((0, 0.04, -0.252), (0.006, 0.004, 0.004), DOT, 0.0))
    ps.append(rbox((0, 0.005, 0.0), (0.03, 0.05, 0.07), STEEL, 0.004)) # frame
    ps.append(rbox((0, 0.035, -0.03), (0.03, 0.012, 0.1), STEEL, 0.003)) # top strap
    ps += trigger_guard(-0.04, 0.0, -0.02, -0.048, STEEL)
    ps.append(rbox((0, -0.065, 0.05), (0.034, 0.11, 0.046), WOOD, 0.012, rot=(0.35, 0, 0)))
    ps.append(rcyl((-0.018, -0.06, 0.05), (0.018, -0.06, 0.05), 0.005, BRASS, v=10)) # grip screw
    finish(ps, "revolver")
    # Cylinder: six chambers with flutes, pivot on its axis.
    c = [rcyl((0, 0.005, -0.055), (0, 0.005, -0.005), 0.028, STEEL, v=24)]
    for k in range(6):
        a = k * math.tau / 6
        x, y = math.cos(a) * 0.016, 0.005 + math.sin(a) * 0.016
        c.append(rcyl((x, y, -0.056), (x, y, -0.054), 0.0055, RUBBER, v=10))
        c.append(rcyl((x, y, -0.004), (x, y, -0.006), 0.005, BRASS, v=10)) # cartridge rims
        fa = a + math.tau / 12
        c.append(rbox((math.cos(fa) * 0.028, 0.005 + math.sin(fa) * 0.028, -0.03), (0.006, 0.006, 0.03), METAL, 0.002, rot=(0, 0, fa)))
    finish(c, "revolver__cylinder", (0, 0.005, -0.03))
    h = [rbox((0, 0.035, 0.04), (0.008, 0.026, 0.012), STEEL, 0.002, rot=(-0.5, 0, 0)),
        rbox((0, 0.05, 0.05), (0.012, 0.006, 0.014), STEEL, 0.002)]
    finish(h, "revolver__hammer", (0, 0.025, 0.035))


# ---------------------------------------------------------------- SMG (Wasp PDW)
def build_smg():
    ps = []
    ps.append(rbox((0, 0.0, -0.08), (0.045, 0.07, 0.3), POLY, 0.008)) # receiver
    ps.append(rbox((0, 0.02, -0.2), (0.05, 0.05, 0.1), POLY, 0.01)) # handguard flare
    for k in range(4):
        for sx in (-1, 1):
            ps.append(rbox((sx * 0.0255, 0.022, -0.17 - k * 0.02), (0.003, 0.02, 0.008), RUBBER, 0.0)) # vents
    ps.append(rcyl((0, 0.01, -0.22), (0, 0.01, -0.33), 0.012, METAL, v=16)) # barrel
    ps.append(rcyl((0, 0.01, -0.33), (0, 0.01, -0.36), 0.016, METAL, v=8)) # flash hider
    ps += rail(-0.2, 0.05, 0.038, 0.022)
    finish([rbox((0, 0.055, -0.04), (0.03, 0.03, 0.06), METAL, 0.006), # reflex sight body (smg__optic)
        rbox((0, 0.058, -0.071), (0.024, 0.022, 0.003), LENS, 0.0),
        rbox((0, 0.058, -0.06), (0.003, 0.003, 0.001), DOT, 0.0)], "smg__optic", (0, 0.04, -0.04))
    irons("smg", -0.19, 0.047, 0.035, 0.047, 0.068)
    ps.append(rbox((0, -0.045, -0.12), (0.036, 0.03, 0.06), POLY, 0.006)) # mag well
    ps += grip((0, -0.07, 0.03), (0.035, 0.1, 0.045), POLY, 0.25)
    ps += trigger_guard(-0.02, 0.01, -0.035, -0.06, POLY)
    # Folding wire stock
    for sx in (-1, 1):
        ps.append(rcyl((sx * 0.014, 0.0, 0.07), (sx * 0.014, -0.01, 0.22), 0.004, METAL, v=8))
    ps.append(rbox((0, -0.02, 0.225), (0.035, 0.07, 0.015), RUBBER, 0.005))
    ps.append(rcyl((0.025, 0.0, -0.08), (0.03, 0.0, -0.08), 0.008, METAL, v=10)) # sling loop
    finish(ps, "smg")
    finish(mag_box((0, -0.05, -0.12), (0, -0.2, -0.1), 0.028, 0.04, 0.02, METAL), "smg__mag", (0, -0.06, -0.12))
    finish([rbox((-0.03, 0.02, -0.1), (0.012, 0.012, 0.025), METAL, 0.003)], "smg__bolt", (-0.03, 0.02, -0.1))


# ---------------------------------------------------------------- shotguns
def build_shotgun(name, furniture, auto):
    ps = []
    ps.append(rcyl((0, 0.025, -0.05), (0, 0.025, -0.66), 0.017, METAL, v=20)) # barrel
    ps.append(rcyl((0, -0.012, -0.08), (0, -0.012, -0.52), 0.015, METAL, v=16)) # tube mag
    ps.append(rcyl((0, -0.012, -0.52), (0, -0.012, -0.55), 0.017, STEEL, v=16)) # mag cap
    ps.append(rbox((0, 0.004, -0.6), (0.01, 0.04, 0.02), METAL, 0.002)) # barrel clamp
    ps.append(rbox((0, 0.0, -0.02), (0.05, 0.075, 0.2), METAL, 0.006)) # receiver
    ps.append(rbox((0.026, 0.01, -0.03), (0.003, 0.03, 0.07), RUBBER, 0.0)) # ejection port
    ps += rail(-0.1, 0.06, 0.042, 0.022)
    ps.append(rbox((0, 0.048, -0.645), (0.006, 0.01, 0.006), STEEL, 0.001)) # bead
    ps.append(rbox((0, 0.048, -0.645), (0.004, 0.004, 0.004), DOT, 0.0))
    ps += trigger_guard(-0.01, 0.04, -0.035, -0.06, METAL)
    ps.append(rbox((0, -0.07, 0.08), (0.04, 0.1, 0.05), furniture, 0.01, rot=(0.3, 0, 0))) # grip
    stock = loft("stock", col, [(0.09, 0.022, -0.035, 0.03), (0.2, 0.024, -0.06, 0.02), (0.34, 0.025, -0.085, 0.015)], furniture, ring=16, power=3.0)
    ps.append(stock)
    ps.append(rbox((0, -0.035, 0.35), (0.05, 0.1, 0.02), RUBBER, 0.008)) # recoil pad
    if auto:
        ps.append(rbox((0, -0.06, -0.05), (0.04, 0.05, 0.08), furniture, 0.008)) # box mag housing
        for sx in (-1, 1):
            ps.append(rbox((sx * 0.026, 0.02, -0.25), (0.004, 0.03, 0.2), METAL, 0.002)) # heat shield rails
        ps.append(rbox((0, 0.05, -0.32), (0.038, 0.012, 0.3), METAL, 0.003))
    else:
        shell = material("Shell", (0.55, 0.07, 0.05), 0.5)
        for k in range(4): # shell carrier on the side
            ps.append(rcyl((-0.03, 0.02, 0.03 - k * 0.022), (-0.042, 0.02, 0.03 - k * 0.022), 0.009, shell, v=10))
    finish(ps, name)
    p = [loft("pump", col, [(-0.22, 0.026, -0.04, 0.012), (-0.25, 0.031, -0.045, 0.016), (-0.35, 0.031, -0.045, 0.016), (-0.38, 0.026, -0.04, 0.012)], furniture, ring=18, power=2.4)]
    for k in range(6):
        p.append(rbox((0, -0.046, -0.26 - k * 0.018), (0.05, 0.004, 0.006), furniture, 0.001)) # grip ribs
    finish(p, name + "__pump", (0, -0.012, -0.3))
    if auto:
        finish([rbox((0.03, 0.02, -0.06), (0.014, 0.014, 0.022), STEEL, 0.003)], name + "__bolt", (0.03, 0.02, -0.06))


# ---------------------------------------------------------------- rifle (AR-77)
def build_rifle():
    ps = []
    ps.append(rbox((0, 0.01, -0.02), (0.05, 0.05, 0.3), METAL, 0.006)) # upper receiver
    ps.append(rbox((0, -0.025, -0.06), (0.046, 0.035, 0.22), METAL, 0.006)) # lower
    ps.append(rbox((0.026, 0.012, -0.04), (0.003, 0.022, 0.06), RUBBER, 0.0)) # ejection port
    ps.append(rcyl((0.028, 0.02, 0.0), (0.04, 0.02, 0.0), 0.008, METAL, v=10)) # forward assist
    # Octagonal handguard with M-LOK slots
    hg = loft("hg", col, [(-0.17, 0.03, -0.025, 0.04), (-0.42, 0.03, -0.025, 0.04)], POLY, ring=8, power=2.0)
    ps.append(hg)
    for k in range(5):
        for sx in (-1, 1):
            ps.append(rbox((sx * 0.029, 0.007, -0.2 - k * 0.045), (0.004, 0.012, 0.03), RUBBER, 0.0))
    ps += rail(-0.42, 0.12, 0.04, 0.022)
    ps.append(rcyl((0, 0.005, -0.42), (0, 0.005, -0.6), 0.011, METAL, v=16)) # barrel
    ps.append(rcyl((0, 0.005, -0.6), (0, 0.005, -0.66), 0.016, METAL, v=8)) # muzzle brake
    for k in range(3):
        for sx in (-1, 1):
            ps.append(rbox((sx * 0.016, 0.005, -0.615 - k * 0.014), (0.004, 0.012, 0.006), RUBBER, 0.0))
    ps.append(rbox((0, -0.06, -0.12), (0.036, 0.04, 0.07), METAL, 0.005)) # mag well
    ps += grip((0, -0.08, 0.06), (0.035, 0.11, 0.045), POLY, 0.3)
    ps += trigger_guard(-0.02, 0.025, -0.045, -0.07, METAL)
    # Collapsible stock on a buffer tube
    ps.append(rcyl((0, 0.0, 0.13), (0, 0.0, 0.3), 0.015, METAL, v=16))
    ps.append(loft("stock", col, [(0.2, 0.022, -0.05, 0.035), (0.33, 0.024, -0.075, 0.03)], POLY, ring=12, power=3.5))
    ps.append(rbox((0, -0.02, 0.338), (0.046, 0.11, 0.015), RUBBER, 0.006))
    # 4x prism scope (ACOG-style) on a tall mount: a forged housing that
    # narrows towards the eyepiece, objective bell, eyepiece with rubber cup,
    # windage/elevation turrets and a fibre-optic illuminator on top. The
    # sight axis is at y = 0.095. It's its own object (rifle__optic) so the
    # Gunsmith can swap it for irons or another optic.
    main = ps
    ps = []
    ps.append(rbox((0, 0.052, -0.06), (0.032, 0.014, 0.07), METAL, 0.003)) # mount base
    ps.append(rbox((0, 0.064, -0.06), (0.022, 0.014, 0.05), METAL, 0.003)) # riser
    ps.append(rcyl((0, 0.095, -0.12), (0, 0.095, -0.03), 0.021, METAL, r2=0.017, v=24)) # housing
    ps.append(rbox((0, 0.082, -0.075), (0.036, 0.022, 0.07), METAL, 0.008)) # forged body
    ps.append(rcyl((0, 0.095, -0.15), (0, 0.095, -0.12), 0.024, METAL, v=24)) # objective bell
    ps.append(rcyl((0, 0.095, -0.151), (0, 0.095, -0.153), 0.02, LENS, v=24)) # objective lens
    ps.append(rcyl((0, 0.095, -0.03), (0, 0.095, -0.005), 0.016, METAL, v=24)) # eyepiece
    ps.append(rcyl((0, 0.095, -0.005), (0, 0.095, 0.008), 0.017, RUBBER, v=24)) # eye cup
    ps.append(rcyl((0, 0.095, 0.0), (0, 0.095, 0.002), 0.013, LENS, v=24)) # ocular lens
    ps.append(rcyl((0.0, 0.118, -0.08), (0.0, 0.128, -0.08), 0.008, METAL, v=12)) # elevation turret
    ps.append(rcyl((0.022, 0.095, -0.08), (0.032, 0.095, -0.08), 0.008, METAL, v=12)) # windage turret
    ps.append(rcyl((0, 0.116, -0.13), (0, 0.116, -0.04), 0.005, DOT, v=8)) # fibre optic
    ps.append(rbox((0, 0.116, -0.135), (0.012, 0.008, 0.012), METAL, 0.002)) # fibre cap
    finish(ps, "rifle__optic", (0, 0.045, -0.06))
    ps = main
    irons("rifle", -0.405, 0.049, 0.075, 0.049, 0.074)
    # Foregrip and flashlight
    finish([rcyl((0, -0.03, -0.32), (0, -0.09, -0.33), 0.015, POLY, v=12)], "rifle__foregrip", (0, -0.03, -0.32))
    ps.append(rcyl((0.035, 0.012, -0.36), (0.035, 0.012, -0.42), 0.012, METAL, v=14))
    ps.append(rcyl((0.035, 0.012, -0.421), (0.035, 0.012, -0.423), 0.01, LENS, v=14))
    finish(ps, "rifle")
    finish(mag_box((0, -0.065, -0.12), (0, -0.23, -0.08), 0.03, 0.06, 0.05, METAL), "rifle__mag", (0, -0.075, -0.12))
    finish([rbox((0, 0.04, 0.12), (0.02, 0.01, 0.03), METAL, 0.002), rbox((0, 0.04, 0.136), (0.04, 0.008, 0.008), METAL, 0.002)], "rifle__charge", (0, 0.04, 0.12))


# ---------------------------------------------------------------- sniper (Longwatch)
def build_sniper():
    """Longwatch: a heavy anti-materiel rail rifle. A thick fluted bull barrel,
    a big slotted muzzle brake, a long 56 mm scope with a sunshade, a deployed
    bipod and a chunky adjustable stock: it should look like it weighs 14 kg."""
    ps = []
    ps.append(rcyl((0, 0.02, -0.2), (0, 0.02, -0.8), 0.02, METAL, v=24)) # bull barrel
    ps.append(rcyl((0, 0.02, -0.8), (0, 0.02, -0.92), 0.03, METAL, v=8)) # muzzle brake
    for k in range(3):
        for sx in (-1, 1):
            ps.append(rbox((sx * 0.03, 0.02, -0.83 - k * 0.03), (0.008, 0.03, 0.014), RUBBER, 0.0))
    ps.append(rbox((0, 0.02, -0.92), (0.07, 0.045, 0.012), METAL, 0.004)) # brake baffle face
    ps.append(rbox((0, -0.005, -0.3), (0.05, 0.045, 0.24), METAL, 0.006)) # forend tube
    ps.append(rbox((0, 0.05, -0.3), (0.024, 0.008, 0.2), METAL, 0.002)) # top rail
    # Deployed bipod, legs splayed forward.
    for sx in (-1, 1):
        ps.append(rcyl((sx * 0.02, -0.02, -0.4), (sx * 0.06, -0.2, -0.5), 0.007, METAL, v=8))
        ps.append(rbox((sx * 0.06, -0.205, -0.5), (0.02, 0.01, 0.03), RUBBER, 0.003))
    ps.append(rcyl((0, 0.02, -0.2), (0, 0.02, -0.78), 0.014, METAL, v=20)) # fluted barrel
    for k in range(6):
        a = k * math.tau / 6
        ps.append(rbox((math.cos(a) * 0.014, 0.02 + math.sin(a) * 0.014, -0.45), (0.003, 0.003, 0.4), RUBBER, 0.0, rot=(0, 0, a)))
    ps.append(rcyl((0, 0.02, -0.78), (0, 0.02, -0.86), 0.02, METAL, v=10)) # suppressor-ish brake
    ps.append(rcyl((0, 0.02, -0.15), (0, 0.02, 0.06), 0.02, METAL, v=20)) # action
    stock = loft("stock", col, [(-0.42, 0.022, -0.035, 0.01), (-0.15, 0.03, -0.06, 0.012), (0.08, 0.03, -0.07, 0.0),
        (0.12, 0.024, -0.11, -0.02), (0.22, 0.026, -0.05, 0.03), (0.4, 0.028, -0.09, 0.035)], WOOD, ring=16, power=3.2)
    ps.append(stock)
    ps.append(rbox((0, -0.025, 0.41), (0.054, 0.13, 0.02), RUBBER, 0.008))
    ps.append(rbox((0, 0.04, 0.3), (0.04, 0.02, 0.1), WOOD, 0.008)) # cheek riser
    ps += trigger_guard(0.01, 0.06, -0.06, -0.09, METAL)
    # Scope with rings, turrets and lenses
    ps.append(rcyl((0, 0.085, -0.22), (0, 0.085, 0.07), 0.019, METAL, v=24))
    ps.append(rcyl((0, 0.085, -0.34), (0, 0.085, -0.22), 0.036, METAL, r2=0.019, v=24)) # big objective bell
    ps.append(rcyl((0, 0.085, -0.42), (0, 0.085, -0.34), 0.037, METAL, v=24)) # sunshade
    ps.append(rcyl((0.0, 0.112, -0.06), (0.0, 0.118, -0.06), 0.015, METAL, v=16)) # heavy elevation turret
    ps.append(rbox((0, -0.04, 0.3), (0.05, 0.06, 0.18), POLY, 0.008)) # stock spine
    ps.append(rbox((0, -0.11, 0.34), (0.03, 0.05, 0.03), METAL, 0.004)) # monopod
    ps.append(rcyl((0, 0.085, 0.05), (0, 0.085, 0.11), 0.017, METAL, r2=0.024, v=24))
    ps.append(rcyl((0, 0.085, -0.341), (0, 0.085, -0.343), 0.033, LENS, v=24))
    ps.append(rcyl((0, 0.085, 0.111), (0, 0.085, 0.113), 0.02, LENS, v=24))
    ps.append(rcyl((0, 0.1, -0.06), (0, 0.112, -0.06), 0.011, METAL, v=14)) # elevation turret
    ps.append(rcyl((0.016, 0.085, -0.06), (0.028, 0.085, -0.06), 0.011, METAL, v=14)) # windage
    for z in (-0.14, 0.02):
        ps.append(rbox((0, 0.06, z), (0.03, 0.04, 0.016), METAL, 0.003))
    # Folded bipod
    for sx in (-1, 1):
        ps.append(rcyl((sx * 0.012, -0.04, -0.38), (sx * 0.012, -0.045, -0.2), 0.005, METAL, v=8))
    finish(ps, "sniper")
    b = [rcyl((0.0, 0.02, -0.04), (0.0, 0.02, 0.08), 0.012, STEEL, v=16),
        rcyl((0.0, 0.02, 0.04), (0.045, 0.005, 0.05), 0.005, STEEL, v=10),
        sphere("knob", col, (0.05, 0.003, 0.05), 0.011, METAL, segs=12)]
    finish(b, "sniper__bolt", (0, 0.02, 0.0))
    finish(mag_box((0, -0.05, -0.02), (0, -0.1, -0.02), 0.03, 0.07, 0.0, METAL), "sniper__mag", (0, -0.06, -0.02))


# ---------------------------------------------------------------- AK-47
def build_ak47():
    """AK-47: stamped receiver with the long top cover, wooden handguard,
    stock and pistol grip, gas tube over the barrel, the hooded front sight
    post near the muzzle, the tangent rear sight, a slant brake, a curved
    30-round mag (ak47__mag) and the charging handle on the right
    (ak47__charge). Iron sight axis y = 0.062."""
    ps = []
    ps.append(rbox((0, 0.0, -0.04), (0.046, 0.06, 0.3), METAL, 0.004)) # receiver
    ps.append(rcyl((0, 0.032, 0.1), (0, 0.032, -0.18), 0.022, METAL, v=16)) # rounded top cover
    ps.append(rbox((0, 0.016, -0.04), (0.044, 0.03, 0.27), METAL, 0.003))
    ps.append(rbox((0.024, 0.0, -0.06), (0.003, 0.018, 0.08), RUBBER, 0.0)) # ejection port
    ps.append(rbox((0.025, -0.012, -0.02), (0.004, 0.01, 0.1), METAL, 0.001)) # safety lever
    ps.append(rcyl((0, 0.008, -0.19), (0, 0.008, -0.62), 0.011, METAL, v=14)) # barrel
    ps.append(rcyl((0, 0.034, -0.19), (0, 0.034, -0.42), 0.012, METAL, v=12)) # gas tube
    ps.append(rbox((0, 0.03, -0.43), (0.026, 0.03, 0.03), METAL, 0.003)) # gas block
    hg = loft("ak_hg", col, [(-0.19, 0.012, -0.018, 0.028), (-0.37, 0.012, -0.018, 0.026)], WOOD, ring=12, power=2.2)
    ps.append(hg)
    ps.append(rcyl((0, 0.036, -0.2), (0, 0.036, -0.37), 0.016, WOOD, v=12)) # upper handguard
    # Front sight: block near the muzzle, a hooded post up to the axis.
    ps.append(rbox((0, 0.02, -0.57), (0.022, 0.024, 0.03), METAL, 0.003))
    ps.append(rbox((0, 0.045, -0.57), (0.004, 0.03, 0.004), STEEL, 0.0))
    for sx in (-1, 1):
        ps.append(rbox((sx * 0.009, 0.05, -0.57), (0.003, 0.036, 0.016), METAL, 0.001))
    ps.append(rcyl((0, 0.067, -0.57), (0, 0.067, -0.565), 0.011, METAL, v=12)) # hood top
    # Rear tangent sight with its notch at the axis.
    ps.append(rbox((0, 0.05, -0.17), (0.03, 0.012, 0.05), METAL, 0.002))
    ps.append(rbox((0, 0.058, -0.15), (0.022, 0.006, 0.04), METAL, 0.001, rot=(-0.12, 0, 0)))
    for sx in (-1, 1):
        ps.append(rbox((sx * 0.007, 0.062, -0.135), (0.008, 0.008, 0.004), STEEL, 0.0))
    # Slant brake.
    ps.append(rcyl((0, 0.008, -0.62), (0, 0.008, -0.67), 0.014, METAL, v=10))
    ps.append(rbox((0, 0.016, -0.67), (0.028, 0.02, 0.012), METAL, 0.002, rot=(0.6, 0, 0)))
    # Wooden pistol grip and fixed wooden stock.
    ps += grip((0, -0.075, 0.05), (0.033, 0.1, 0.044), WOOD, 0.35)
    ps += trigger_guard(-0.03, 0.02, -0.03, -0.06, METAL)
    ps.append(loft("ak_stock", col, [(0.1, 0.02, -0.045, 0.012), (0.24, 0.022, -0.09, -0.005), (0.36, 0.024, -0.12, -0.02)], WOOD, ring=12, power=3.0))
    ps.append(rbox((0, -0.045, 0.365), (0.05, 0.13, 0.012), METAL, 0.004))
    finish(ps, "ak47")
    finish(mag_box((0, -0.03, -0.11), (0, -0.21, -0.03), 0.028, 0.05, 0.09, METAL), "ak47__mag", (0, -0.04, -0.11))
    finish([rbox((0.03, 0.012, -0.08), (0.02, 0.01, 0.012), METAL, 0.002)], "ak47__charge", (0.03, 0.012, -0.08))


# ---------------------------------------------------------------- rocket launcher
def build_rocket():
    ps = []
    ps.append(rcyl((0, 0.03, 0.25), (0, 0.03, -0.75), 0.07, OLIVE, v=28))
    for z in (-0.74, 0.24):
        ps.append(rcyl((0, 0.03, z - 0.035), (0, 0.03, z + 0.035), 0.08, METAL, v=28))
    ps.append(rcyl((0, 0.03, 0.27), (0, 0.03, 0.275), 0.06, RUBBER, v=28)) # rear blast hole
    for z in (-0.5, -0.1):
        ps.append(rcyl((0, 0.03, z - 0.01), (0, 0.03, z + 0.01), 0.074, RUBBER, v=28)) # straps
    # Warning stencils as raised strips
    ps.append(rbox((0.071, 0.03, -0.3), (0.003, 0.02, 0.18), material("Stencil", (0.7, 0.6, 0.15), 0.6)))
    ps.append(rbox((0, 0.12, -0.15), (0.04, 0.05, 0.12), METAL, 0.006)) # optic
    ps.append(rcyl((0, 0.13, -0.212), (0, 0.13, -0.214), 0.016, LENS, v=16))
    ps.append(rbox((0, 0.13, -0.21), (0.004, 0.004, 0.002), DOT, 0.0))
    ps.append(rbox((0, 0.095, -0.15), (0.03, 0.02, 0.05), METAL, 0.003))
    ps += grip((0, -0.1, 0.0), (0.035, 0.11, 0.045), POLY, 0.25)
    ps.append(rbox((0, -0.09, -0.3), (0.035, 0.1, 0.045), POLY, 0.008, rot=(-0.1, 0, 0)))
    ps += trigger_guard(-0.04, 0.0, -0.045, -0.07, METAL)
    finish(ps, "rocket")
    w = [rcyl((0, 0.03, -0.75), (0, 0.03, -0.8), 0.045, material("Warhead", (0.4, 0.1, 0.05), 0.5, 0.3), v=20),
        rcyl((0, 0.03, -0.8), (0, 0.03, -0.9), 0.055, material("Warhead", (0.4, 0.1, 0.05), 0.5, 0.3), r2=0.0, v=20),
        rcyl((0, 0.03, -0.9), (0, 0.03, -0.92), 0.006, STEEL, v=8)]
    finish(w, "rocket__warhead", (0, 0.03, -0.75))


# ---------------------------------------------------------------- combat knife
def build_knife():
    # Clip-point blade profile in the y/z plane, extruded thin, with a bevelled edge.
    prof = [(0.0, -0.035), (0.012, -0.04), (0.016, -0.12), (0.01, -0.2), (0.0, -0.245), (-0.012, -0.21), (-0.014, -0.12), (-0.012, -0.04)]
    verts, faces = [], []
    for x in (-0.004, 0.004):
        for (y, z) in prof:
            verts.append((x, y, z))
    n = len(prof)
    faces.append(list(range(n)))
    faces.append(list(reversed(range(n, 2 * n))))
    for i in range(n):
        j = (i + 1) % n
        faces.append([i, j, j + n, i + n])
    blade = poly_mesh("blade", col, verts, faces, STEEL)
    add_bevel(blade, 0.0015)
    ps = [blade]
    ps.append(rbox((0, 0.009, -0.11), (0.0085, 0.004, 0.11), METAL, 0.0)) # fuller
    ps.append(rbox((0, 0.0, -0.03), (0.012, 0.05, 0.012), METAL, 0.002)) # guard
    ps.append(rcyl((0, 0.0, -0.025), (0, 0.0, 0.08), 0.014, RUBBER, r2=0.016, v=14)) # handle
    for k in range(5):
        ps.append(rcyl((0, 0.0, -0.01 + k * 0.018), (0, 0.0, -0.004 + k * 0.018), 0.0165, POLY, v=14))
    ps.append(rcyl((0, 0.0, 0.08), (0, 0.0, 0.095), 0.017, METAL, r2=0.012, v=14)) # pommel
    finish(ps, "knife")


# ---------------------------------------------------------------- first-person gloves
def finger(base, joints, r, mat=GLOVE):
    """A finger as a chain of tapered tubes through Godot points."""
    ps = []
    pts = [base] + joints
    for i, (a, b) in enumerate(zip(pts, pts[1:])):
        ra = r * (1.0 - 0.12 * i)
        ps.append(rcyl(a, b, ra, mat, r2=ra * 0.9, v=10))
        ps.append(sphere("k", col, b, ra * 0.95, mat, segs=10))
    ps.append(sphere("k0", col, base, r, mat, segs=10))
    return ps


def around(theta_deg, y, rad, cx=0.0, cz=0.0):
    t = math.radians(theta_deg)
    return (cx + math.cos(t) * rad, y, cz + math.sin(t) * rad)


def build_hands():
    """Hand_Grip: right hand wrapped round a vertical grip (axis = local y,
    grip centre at the origin, palm on the back-right). Hand_Support: the
    same wrap, looser, for a fore-end. Hand_Point: index finger out, for
    pressing the helmet switch. The wrist ends at about (0.02, -0.05, 0.06)."""
    for name, curl, open_index in (("Hand_Grip", 1.0, False), ("Hand_Support", 0.75, False), ("Hand_Point", 1.0, True)):
        ps = []
        # Palm: a rounded slab on the back/right of the grip.
        palm = sphere("palm", col, (0.02, -0.004, 0.026), 0.042, GLOVE, scale=(0.75, 1.3, 0.72), segs=18)
        ps.append(palm)
        ps.append(rbox((0.034, 0.005, 0.03), (0.012, 0.05, 0.04), PAD, 0.006, rot=(0, -0.7, 0))) # knuckle armour
        for k in range(4):
            ps.append(sphere("knuckle", col, (0.033, 0.03 - k * 0.019, 0.006), 0.0105, PAD, segs=10))
        R = 0.028 * (1.0 + (1.0 - curl) * 0.5)
        for k in range(4):
            y = 0.03 - k * 0.019
            r = 0.0105 - k * 0.0007
            if open_index and k == 0:
                ps += finger(around(10, y, R), [(0.04, y + 0.002, -0.03), (0.04, y + 0.004, -0.06), (0.039, y + 0.004, -0.08)], r)
                continue
            if open_index: # fist: fingers curl into the palm
                ps += finger(around(10, y, R * 0.8), [around(-40, y, R * 0.55, 0.02, 0.0), around(-120, y - 0.002, R * 0.4, 0.02, 0.0)], r)
                continue
            span = 75.0 * curl
            ps += finger(around(15, y, R), [around(15 - span, y, R), around(15 - span * 2, y - 0.002, R), around(15 - span * 2.6, y - 0.004, R * 0.95)], r)
        # Thumb along the left side, tip pointing forward.
        tb = around(130, 0.02, R * 0.9)
        if open_index:
            ps += finger(tb, [(-0.005, 0.03, -0.01), (0.012, 0.03, -0.03)], 0.0095)
        else:
            ps += finger(tb, [(-0.03, 0.032, 0.0), (-0.028, 0.038, -0.025)], 0.0095)
        # Cuff
        ps.append(rcyl((0.022, -0.04, 0.05), (0.03, -0.07, 0.075), 0.032, GLOVE, r2=0.034, v=16))
        ps.append(rcyl((0.03, -0.07, 0.075), (0.033, -0.08, 0.083), 0.036, PAD, v=16))
        finish(ps, name)
    # Wrist computer worn over the left sleeve (shows in the inspect and the
    # infrared switch animation). Along local y like a forearm, screen on +x.
    b = [rcyl((0, 0.0, 0), (0, -0.09, 0), 0.046, PAD, r2=0.05, v=18),
        rbox((0.044, -0.045, 0), (0.016, 0.06, 0.05), material("Device", (0.08, 0.085, 0.09), 0.4, 0.6), 0.004),
        rbox((0.0525, -0.045, 0), (0.002, 0.045, 0.036), SCREEN, 0.0)]
    for k in range(3):
        b.append(rbox((0.0525, -0.07 + k * 0.004, 0.022), (0.003, 0.002, 0.004), DOT, 0.0))
    finish(b, "Bracer")


# ---------------------------------------------------------------- reload props
def build_reload_props():
    """Things the left hand carries during a reload: a 12-gauge shell and a
    six-round speedloader. Origins in the middle, along local z."""
    hull = material("Shell", (0.55, 0.07, 0.05), 0.5)
    finish([rcyl((0, 0, -0.03), (0, 0, 0.025), 0.0095, hull, v=14),
        rcyl((0, 0, 0.025), (0, 0, 0.037), 0.0105, BRASS, v=14),
        rcyl((0, 0, 0.037), (0, 0, 0.039), 0.0112, BRASS, v=14)], "shell_12g")
    ps = [rcyl((0, 0, 0.0), (0, 0, 0.02), 0.026, POLY, v=20), rcyl((0, 0, 0.02), (0, 0, 0.045), 0.009, POLY, v=12)]
    for k in range(6):
        a = k * math.tau / 6
        x, y = math.cos(a) * 0.016, math.sin(a) * 0.016
        ps.append(rcyl((x, y, -0.03), (x, y, 0.0), 0.0045, BRASS, v=8))
        ps.append(rcyl((x, y, -0.036), (x, y, -0.03), 0.0045, material("Lead", (0.35, 0.35, 0.37), 0.5, 0.4), r2=0.002, v=8))
    finish(ps, "speedloader")


# ---------------------------------------------------------------- v2.2 arsenal (original designs)
HAZARD = material("Hazard", (0.95, 0.42, 0.05), 0.5, 0.1)
CYANG = material("CyanGlow", (0.2, 0.9, 1.0), 0.3, 0.0, emit=(0.25, 0.9, 1.0), emit_strength=4.0)


def build_sawcarbine():
    """Ripcord Sawcarbine: a slab-sided carbine; under the barrel, a chain bar
    with an orange guard and a motor housing ahead of the trigger. The chain
    teeth themselves are added (and spun) by view_model.gd."""
    ps = []
    ps.append(rbox((0, 0.012, -0.04), (0.054, 0.06, 0.34), METAL, 0.008)) # receiver
    ps.append(rbox((0, 0.048, -0.04), (0.04, 0.012, 0.3), POLY, 0.004)) # top cover
    ps += rail(-0.2, 0.1, 0.056, 0.022)
    ps.append(rbox((0.028, 0.02, -0.02), (0.003, 0.02, 0.07), RUBBER, 0.0)) # ejection port
    ps.append(rcyl((0, 0.016, -0.21), (0, 0.016, -0.5), 0.012, METAL, v=16)) # barrel
    ps.append(rcyl((0, 0.016, -0.5), (0, 0.016, -0.56), 0.019, METAL, v=6)) # hex muzzle
    ps.append(rbox((0, -0.03, -0.17), (0.07, 0.07, 0.11), POLY, 0.012)) # motor housing
    for k in range(4): # cooling fins
        ps.append(rbox((0.037, -0.03, -0.14 - k * 0.022), (0.006, 0.05, 0.008), METAL, 0.0))
        ps.append(rbox((-0.037, -0.03, -0.14 - k * 0.022), (0.006, 0.05, 0.008), METAL, 0.0))
    ps.append(rbox((0, -0.045, -0.4), (0.012, 0.05, 0.44), STEEL, 0.004)) # chain bar
    ps.append(rbox((0, -0.012, -0.36), (0.05, 0.016, 0.34), HAZARD, 0.004)) # blade guard
    ps.append(rbox((0.026, -0.03, -0.36), (0.004, 0.03, 0.3), HAZARD, 0.0))
    ps.append(rbox((-0.026, -0.03, -0.36), (0.004, 0.03, 0.3), HAZARD, 0.0))
    ps.append(rbox((0.03, 0.03, -0.1), (0.004, 0.006, 0.18), CYANG, 0.0)) # status strip
    ps.append(rbox((0, -0.06, -0.02), (0.036, 0.04, 0.06), METAL, 0.005)) # mag well
    ps += grip((0, -0.085, 0.07), (0.036, 0.11, 0.046), POLY, 0.28)
    ps += trigger_guard(-0.005, 0.04, -0.045, -0.07, METAL)
    ps.append(rbox((0, 0.0, 0.2), (0.044, 0.07, 0.14), POLY, 0.012)) # stock block
    ps.append(rbox((0, -0.01, 0.276), (0.048, 0.1, 0.014), RUBBER, 0.006))
    ps.append(rbox((0, 0.075, -0.06), (0.03, 0.022, 0.05), METAL, 0.004)) # reflex sight
    ps.append(rbox((0, 0.09, -0.08), (0.03, 0.03, 0.004), LENS, 0.0))
    finish(ps, "sawcarbine")
    finish(mag_box((0, -0.065, -0.02), (0, -0.2, 0.01), 0.03, 0.058, 0.03, METAL), "sawcarbine__mag", (0, -0.075, -0.02))


def build_dmr():
    """Vanta Marksman: long fluted barrel, skeleton stock, a long tube scope."""
    ps = []
    ps.append(rbox((0, 0.008, -0.03), (0.046, 0.05, 0.32), METAL, 0.006))
    ps.append(rbox((0, -0.028, -0.07), (0.042, 0.03, 0.2), METAL, 0.006))
    hg = loft("dmr_hg", col, [(-0.19, 0.012, -0.022, 0.036), (-0.5, 0.012, -0.022, 0.034)], POLY, ring=10, power=3.0)
    ps.append(hg)
    ps.append(rcyl((0, 0.008, -0.5), (0, 0.008, -0.74), 0.0105, METAL, v=12)) # fluted barrel
    for k in range(6):
        a = k * math.tau / 6
        ps.append(rbox((math.cos(a) * 0.009, 0.008 + math.sin(a) * 0.009, -0.6), (0.003, 0.003, 0.2), RUBBER, 0.0))
    ps.append(rcyl((0, 0.008, -0.74), (0, 0.008, -0.79), 0.015, METAL, v=8)) # brake
    ps.append(rbox((0, -0.06, -0.1), (0.034, 0.04, 0.06), METAL, 0.005))
    ps += grip((0, -0.08, 0.06), (0.034, 0.11, 0.044), POLY, 0.25)
    ps += trigger_guard(-0.02, 0.025, -0.045, -0.07, METAL)
    # Skeleton stock: two struts and a cheek riser.
    ps.append(rbox((0, 0.02, 0.22), (0.016, 0.018, 0.2), POLY, 0.004))
    ps.append(rbox((0, -0.05, 0.22), (0.016, 0.014, 0.2), POLY, 0.004))
    ps.append(rbox((0, -0.015, 0.33), (0.04, 0.1, 0.02), RUBBER, 0.006))
    ps.append(rbox((0, 0.038, 0.2), (0.026, 0.012, 0.08), POLY, 0.004))
    # Tube scope on rings; sight axis y = 0.1 (dmr__optic).
    main = ps
    ps = []
    ps.append(rcyl((0, 0.1, -0.2), (0, 0.1, 0.03), 0.017, METAL, v=24))
    ps.append(rcyl((0, 0.1, -0.26), (0, 0.1, -0.2), 0.024, METAL, r2=0.017, v=24))
    ps.append(rcyl((0, 0.1, -0.261), (0, 0.1, -0.263), 0.022, LENS, v=24))
    ps.append(rcyl((0, 0.1, 0.03), (0, 0.1, 0.06), 0.019, RUBBER, v=24))
    ps.append(rcyl((0, 0.12, -0.08), (0, 0.13, -0.08), 0.009, METAL, v=12))
    for z in (-0.15, -0.01):
        ps.append(rbox((0, 0.07, z), (0.02, 0.05, 0.016), METAL, 0.003))
    finish(ps, "dmr__optic", (0, 0.045, -0.08))
    ps = main
    ps += rail(-0.17, 0.07, 0.033, 0.022)
    irons("dmr", -0.49, 0.022, 0.08, 0.042, 0.066)
    finish(ps, "dmr")
    finish(mag_box((0, -0.065, -0.1), (0, -0.17, -0.09), 0.028, 0.05, 0.015, METAL), "dmr__mag", (0, -0.075, -0.1))


def build_lmg():
    """Bulwark LMG: a boxy receiver, a perforated barrel shroud, a carry
    handle, a folded bipod and a 120-round drum hanging below."""
    ps = []
    ps.append(rbox((0, 0.015, -0.03), (0.07, 0.07, 0.36), METAL, 0.01))
    ps.append(rbox((0, 0.058, -0.06), (0.062, 0.018, 0.24), METAL, 0.006)) # feed cover
    ps += rail(-0.18, 0.08, 0.068, 0.022)
    ps.append(rcyl((0, 0.02, -0.21), (0, 0.02, -0.6), 0.03, METAL, v=18)) # shroud
    for k in range(7):
        for a in range(4):
            ang = a * math.tau / 4 + 0.4
            ps.append(rcyl((math.cos(ang) * 0.029, 0.02 + math.sin(ang) * 0.029, -0.25 - k * 0.048),
                (math.cos(ang) * 0.031, 0.02 + math.sin(ang) * 0.031, -0.25 - k * 0.048), 0.008, RUBBER, v=8))
    ps.append(rcyl((0, 0.02, -0.6), (0, 0.02, -0.68), 0.014, METAL, v=12)) # barrel
    ps.append(rcyl((0, 0.02, -0.68), (0, 0.02, -0.72), 0.02, METAL, v=6))
    # Carry handle and a folded bipod under the shroud.
    ps.append(rbox((0.05, 0.06, -0.22), (0.014, 0.016, 0.14), POLY, 0.004)) # carry handle, off to the side (clear of the sights)
    for z in (-0.16, -0.28):
        ps.append(rbox((0.042, 0.05, z), (0.02, 0.012, 0.014), POLY, 0.003))
    irons("lmg", -0.58, 0.05, 0.06, 0.077, 0.098)
    for sx in (-1, 1):
        ps.append(rcyl((sx * 0.012, -0.015, -0.56), (sx * 0.014, -0.02, -0.34), 0.006, METAL, v=8))
    ps += grip((0, -0.09, 0.08), (0.038, 0.11, 0.048), POLY, 0.3)
    ps += trigger_guard(0.0, 0.05, -0.045, -0.075, METAL)
    finish([rcyl((0, -0.04, -0.32), (0, -0.1, -0.33), 0.017, POLY, v=12)], "lmg__foregrip", (0, -0.04, -0.32)) # front grip
    ps.append(loft("lmg_stock", col, [(0.16, 0.03, -0.04, 0.04), (0.34, 0.032, -0.09, 0.034)], POLY, ring=12, power=3.5))
    ps.append(rbox((0, -0.03, 0.35), (0.05, 0.12, 0.016), RUBBER, 0.006))
    ps.append(rbox((0.036, 0.03, -0.05), (0.003, 0.006, 0.2), HAZARD, 0.0))
    finish(ps, "lmg")
    drum = [rcyl((-0.03, -0.11, -0.08), (0.03, -0.11, -0.08), 0.075, METAL, v=24),
        rcyl((-0.032, -0.11, -0.08), (-0.03, -0.11, -0.08), 0.06, POLY, v=24),
        rbox((0, -0.035, -0.08), (0.04, 0.04, 0.05), METAL, 0.004)]
    finish(drum, "lmg__mag", (0, -0.04, -0.08))


def build_machine_pistol():
    """Kite Machine Pistol: a squared-off frame, a compensator, a long mag."""
    ps = []
    ps.append(rbox((0, -0.012, -0.04), (0.032, 0.028, 0.18), POLY, 0.004))
    ps += trigger_guard(-0.04, 0.0, -0.025, -0.055, POLY)
    ps += grip((0, -0.07, 0.025), (0.032, 0.11, 0.046), POLY, 0.18)
    ps.append(rbox((0, -0.03, 0.06), (0.02, 0.02, 0.04), METAL, 0.003)) # stock stub
    ps.append(rbox((0.018, -0.005, -0.03), (0.004, 0.012, 0.04), HAZARD, 0.0)) # fire selector
    finish(ps, "machine_pistol")
    s = [rbox((0, 0.017, -0.05), (0.036, 0.032, 0.21), METAL, 0.004)]
    s += serrations(0.0182, 0.006, 0.028, 0.01, 0.04, 6, METAL)
    s.append(rbox((0, 0.017, -0.17), (0.034, 0.03, 0.04), METAL, 0.004)) # compensator
    for k in range(3):
        s.append(rbox((0, 0.034, -0.16 - k * 0.012), (0.014, 0.004, 0.006), RUBBER, 0.0))
    s.append(rbox((0, 0.039, -0.145), (0.005, 0.008, 0.008), STEEL, 0.001))
    s.append(rbox((0, 0.041, -0.146), (0.0022, 0.0022, 0.002), DOT, 0.0))
    s.append(rbox((0, 0.04, 0.035), (0.016, 0.01, 0.008), STEEL, 0.001))
    finish(s, "machine_pistol__slide")
    finish(mag_box((0, -0.03, 0.025), (0, -0.2, 0.05), 0.026, 0.034, 0.01, METAL, POLY), "machine_pistol__mag", (0, -0.12, 0.04))


def _flat_blade(prof, thick, m):
    """Extrude a y/z outline `prof` to a blade `thick` metres thick."""
    verts, faces = [], []
    for x in (-thick * 0.5, thick * 0.5):
        for (y, z) in prof:
            verts.append((x, y, z))
    n = len(prof)
    faces.append(list(range(n)))
    faces.append(list(reversed(range(n, 2 * n))))
    for i in range(n):
        j = (i + 1) % n
        faces.append([i, j, j + n, i + n])
    b = poly_mesh("blade", col, verts, faces, m)
    add_bevel(b, 0.0015)
    return b


def build_cleaver():
    """Butcher Cleaver: a heavy squared blade with a hanging hole, wrapped grip."""
    ps = [_flat_blade([(0.0, -0.04), (0.11, -0.05), (0.12, -0.33), (0.0, -0.34), (-0.015, -0.2), (-0.012, -0.05)], 0.008, STEEL)]
    ps.append(rcyl((-0.004, 0.085, -0.3), (0.004, 0.085, -0.3), 0.012, RUBBER, v=16)) # the hole
    ps.append(rbox((0, 0.01, -0.19), (0.0095, 0.012, 0.28), METAL, 0.0)) # spine
    ps.append(rcyl((0, 0.0, -0.04), (0, 0.0, 0.12), 0.016, RUBBER, r2=0.018, v=14))
    for k in range(6):
        ps.append(rcyl((0, 0.0, -0.03 + k * 0.025), (0, 0.0, -0.02 + k * 0.025), 0.019, HAZARD, v=14)) # tape wraps
    ps.append(rcyl((0, 0.0, 0.12), (0, 0.0, 0.135), 0.02, METAL, v=14))
    finish(ps, "cleaver")


def build_sledge():
    """Breach Sledge: a long haft and a blocky head, a spike on the back face."""
    ps = [rcyl((0, 0.0, -0.62), (0, 0.0, 0.24), 0.017, WOOD, v=14)]
    for k in range(5):
        ps.append(rcyl((0, 0.0, 0.08 + k * 0.03), (0, 0.0, 0.095 + k * 0.03), 0.02, RUBBER, v=14)) # grip wraps
    ps.append(rbox((0, 0.0, -0.66), (0.075, 0.2, 0.09), METAL, 0.012)) # head
    ps.append(rbox((0, 0.105, -0.66), (0.085, 0.02, 0.1), STEEL, 0.006)) # striking face
    ps.append(rcyl((0, -0.1, -0.66), (0, -0.17, -0.66), 0.03, STEEL, r2=0.004, v=12)) # spike
    ps.append(rbox((0.04, 0.0, -0.66), (0.004, 0.16, 0.05), HAZARD, 0.0))
    ps.append(rbox((-0.04, 0.0, -0.66), (0.004, 0.16, 0.05), HAZARD, 0.0))
    finish(ps, "sledge")


def build_machete():
    """Ash Machete: a long, slightly curved blade widening toward the tip."""
    prof = [(0.0, -0.04)]
    for k in range(1, 9):
        z = -0.04 - k * 0.055
        prof.append((0.022 + k * 0.004 + 0.012 * math.sin(k / 8.0 * math.pi), z))
    prof += [(0.03, -0.52), (-0.01, -0.53), (-0.016, -0.3), (-0.014, -0.05)]
    ps = [_flat_blade(prof, 0.005, STEEL)]
    ps.append(rbox((0, -0.005, -0.27), (0.0055, 0.008, 0.42), METAL, 0.0)) # spine
    ps.append(rbox((0, 0.012, -0.035), (0.012, 0.06, 0.012), METAL, 0.002)) # guard
    ps.append(rcyl((0, 0.0, -0.03), (0, 0.0, 0.1), 0.015, RUBBER, r2=0.017, v=14))
    ps.append(rcyl((0, 0.0, 0.1), (0, 0.0, 0.112), 0.018, METAL, v=14))
    finish(ps, "machete")



build_reload_props()
build_pistol()
build_revolver()
build_smg()
build_shotgun("shotgun", WOOD, False)
build_shotgun("auto_shotgun", POLY, True)
build_rifle()
build_ak47()
build_attachments()
build_sniper()
build_rocket()
build_knife()
build_sawcarbine()
build_dmr()
build_lmg()
build_machine_pistol()
build_cleaver()
build_sledge()
build_machete()
build_hands()
if os.environ.get("HARROW_EXPORT", "1") == "1":
    export_glb(col, "weapons.glb")
# Lay them out in a row to look at them.
for i, ob in enumerate(o for o in col.objects if not o.hide_render and "__" not in o.name):
    dx = i * 0.5 - 3.0
    for o in col.objects:
        if o.name == ob.name or o.name.startswith(ob.name + "__"):
            o.location.x += dx
            o.location.z += 3.0
            o.location.y += 80.0
print("weapons done", len(col.objects))
