"""The Listener's head -> assets/models/listener_head.glb

Listener_Head: a blind infected's head, origin at the neck joint (Godot
humanoid head pivot), facing -Z. No eyes, just a smooth swollen brow where
they were; the skull splits into a ring of fleshy fungal fans that open like
ears, a hanging split jaw with needle teeth, and glowing gill slits down the
fans. Materials: ListenerSkin, ListenerFan (translucent glow edge), ListenerTeeth.
All generated here, so it's free to use.
"""
import bpy, bmesh, math, os
from mathutils import Vector, Matrix, noise
exec(open(r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project\tools\blender\common.py").read())


def build_listener():
    col = fresh_collection("Listener")
    skin = material("ListenerSkin", (0.42, 0.43, 0.44), 0.5)
    fan = material("ListenerFan", (0.28, 0.1, 0.12), 0.45, 0.0, emit=(0.8, 0.15, 0.2), emit_strength=0.35)
    teeth = material("ListenerTeeth", (0.85, 0.82, 0.7), 0.35)
    parts = []
    # Cranium: an elongated, eyeless dome; the brow swells forward over flat skin.
    cr = sphere("Cranium", col, (0, 0.11, 0.0), 0.12, skin, scale=(0.9, 1.15, 1.05), segs=20)
    parts.append(cr)
    brow = sphere("Brow", col, (0, 0.1, -0.085), 0.07, skin, scale=(1.3, 0.55, 0.6), segs=14)
    parts.append(brow)
    # Split jaw hanging open, two halves with needle teeth.
    for sx in (-1, 1):
        j = box("Jaw", col, (sx * 0.04, -0.03, -0.07), (0.055, 0.035, 0.15), skin, bevel=0.012, rot=(0.6, 0, sx * 0.3))
        parts.append(j)
        for k in range(5):
            parts.append(cylinder("Tooth", col, (sx * (0.02 + k * 0.006), 0.005, -0.03 - k * 0.022),
                (sx * (0.02 + k * 0.006), 0.045, -0.035 - k * 0.022), 0.006, 0.0, teeth, verts=5))
    # The fans: six curved fleshy fins around the back and sides of the skull,
    # each a bent, tapered strip with ribs.
    for i in range(6):
        a = math.radians(-95 + i * 38)  # around the skull, from one side over the back to the other
        bm = bmesh.new()
        rows, cols = 8, 5
        verts = []
        for r in range(rows + 1):
            t = r / rows
            row = []
            for c in range(cols + 1):
                u = c / cols - 0.5
                width = 0.09 * math.sin(math.pi * (0.15 + 0.85 * t)) + 0.01
                out = 0.09 + t * 0.14  # grows outward
                up = 0.1 + t * 0.12 + math.sin(t * math.pi) * 0.03
                ripple = math.sin(u * 9.0 + t * 6.0 + i) * 0.012
                x = math.sin(a) * out + math.cos(a) * u * width
                z = math.cos(a) * out - math.sin(a) * u * width
                row.append(bm.verts.new(G(x, up + ripple + u * u * 0.05, z)))
            verts.append(row)
        for r in range(rows):
            for c in range(cols):
                bm.faces.new((verts[r][c], verts[r][c + 1], verts[r + 1][c + 1], verts[r + 1][c]))
        ob = mesh_object("Fan", bm, col, fan)
        sol = ob.modifiers.new("Solid", "SOLIDIFY")
        sol.thickness = 0.008
        parts.append(ob)
    head = join(parts, "Listener_Head")
    smooth_by_angle(head, 40)
    return col


c = build_listener()
if os.environ.get("HARROW_EXPORT", "1") == "1":
    export_glb(c, "listener_head.glb")
