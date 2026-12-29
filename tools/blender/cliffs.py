"""Mountain cliffs for The Ascent -> assets/models/cliffs.glb

Cliff_0..3: granite cliff segments about 16 m wide, 20-34 m tall and 12 m
deep, origin on the ground at the middle of the foot of the face. The face
looks down -Z in Godot, leans back as it rises and breaks into a jagged ridge
at the top. Horizontal strata, fractal noise and overhangs give it a rock
look; every upward-facing face gets snow (material CliffSnow), the rest is
CliffRock. level_builder.gd adds its own box collision behind the face.
All generated here, so it's free to use.
"""
import bpy, bmesh, math, os, random
from mathutils import Vector, noise
exec(open(r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project\tools\blender\common.py").read())

W, D = 16.0, 12.0


def build_cliffs():
    col = fresh_collection("Cliffs")
    rock = material("CliffRock", (0.27, 0.28, 0.31), 0.92)
    snow = material("CliffSnow", (0.88, 0.91, 0.97), 0.75)
    for v, H in enumerate((22.0, 30.0, 26.0, 34.0)):
        rnd = random.Random(31 + v * 7)
        off = Vector((v * 13.7, v * 5.3, 0.0))
        lean = rnd.uniform(3.0, 6.0)
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=2.0)
        bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=24, use_grid_fill=True)
        for vert in bm.verts:
            ux, uz, uy = vert.co.x, -vert.co.y, vert.co.z # unit cube in Godot axes
            t = (uy + 1.0) * 0.5 # 0 at the foot, 1 at the top
            # Jagged ridge: the height varies along the cliff, with spires.
            ridge = 0.62 + 0.38 * abs(noise.noise(Vector((ux * 1.7, 0.0, 0.0)) + off)) * 2.0
            ridge = min(ridge, 1.0) * (0.85 + 0.15 * math.cos(ux * 2.3 + v))
            gx = ux * W * 0.5 * (1.0 - 0.3 * t * t)
            gy = t * H * ridge
            gz = (uz + 1.0) * 0.5 * D + t * lean
            p = Vector((gx, gy, gz))
            # Rock: fractal lumps, stronger on the face than at the foot.
            n = Vector((noise.fractal(p * 0.12 + off, 0.55, 2.0, 4),
                        noise.fractal(p * 0.12 + off + Vector((3.1, 0, 0)), 0.55, 2.0, 4),
                        noise.fractal(p * 0.12 + off + Vector((0, 7.7, 0)), 0.55, 2.0, 4)))
            p += n * (1.0 + 0.9 * t)
            # Strata: horizontal ledges stepping in and out of the face.
            if uz < 0.9:
                p.z += math.sin(p.y * 0.9 + v) * 0.35 + (math.floor(p.y / 3.2) % 2) * 0.5
            p.y = max(p.y, -0.4) # foot sits on (slightly into) the ground
            vert.co = G(p.x, p.y, p.z)
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.05)
        bm.normal_update()
        ob = mesh_object("Cliff_%d" % v, bm, col, rock)
        ob.data.materials.append(snow)
        for f in ob.data.polygons:
            if f.normal.z > 0.55: # facing up (Blender Z): snow settles there
                f.material_index = 1
        smooth_by_angle(ob, 60)
        ob.location.x = v * 20.0 - 30.0
    return col


c = build_cliffs()
if os.environ.get("HARROW_EXPORT", "1") == "1":
    for ob in c.objects:
        ob.location.x = 0.0
    export_glb(c, "cliffs.glb")
    for i, ob in enumerate(c.objects):
        ob.location.x = i * 20.0 - 30.0
