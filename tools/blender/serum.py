"""Combat serum injector -> assets/models/serum.glb

Serum_0: an auto-injector about 18 cm long, standing upright (origin at its
base): a gunmetal grip with ribbing, a glass window showing the glowing
serum, a cap with a needle guard, and a cracked research-tag band.
Materials swapped in game: SerumGlow (the serum colour). Metal, Glass, Tag
are kept. Case_0: an open steel case with foam slots that holds three.
All geometry is generated here, so it's free to use.
"""
import bpy, bmesh, math, os
from mathutils import Vector
exec(open(r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project\tools\blender\common.py").read())

METAL = material("Metal", (0.2, 0.21, 0.23), 0.3, 0.9)
GLASS = material("Glass", (0.6, 0.7, 0.75), 0.05, 0.0, alpha=0.35)
GLOW = material("SerumGlow", (0.3, 1.0, 0.4), 0.2, 0.0, emit=(0.3, 1.0, 0.4), emit_strength=6.0)
TAG = material("Tag", (0.9, 0.75, 0.1), 0.5, 0.2)
FOAM = material("Foam", (0.05, 0.05, 0.06), 0.95, 0.0)

col = fresh_collection("Serum")
p = [cylinder("Base", col, (0, 0, 0), (0, 0.02, 0), 0.02, 0.022, METAL, verts=16),
    cylinder("Grip", col, (0, 0.02, 0), (0, 0.08, 0), 0.019, 0.019, METAL, verts=16)]
for k in range(5):
    y = 0.027 + k * 0.011
    p.append(cylinder("Rib", col, (0, y, 0), (0, y + 0.004, 0), 0.0205, 0.0205, METAL, verts=16))
p.append(cylinder("Window", col, (0, 0.08, 0), (0, 0.14, 0), 0.017, 0.017, GLASS, verts=16))
p.append(cylinder("Serum", col, (0, 0.082, 0), (0, 0.136, 0), 0.0125, 0.0125, GLOW, verts=12))
for a in range(3):
    ang = a / 3 * math.tau
    p.append(box("Rail", col, (math.sin(ang) * 0.017, 0.11, math.cos(ang) * 0.017), (0.004, 0.06, 0.004), METAL))
p.append(cylinder("Cap", col, (0, 0.14, 0), (0, 0.165, 0), 0.019, 0.014, METAL, verts=16))
p.append(cylinder("Guard", col, (0, 0.165, 0), (0, 0.18, 0), 0.008, 0.006, TAG, verts=12))
p.append(cylinder("Band", col, (0, 0.05, 0), (0, 0.058, 0), 0.0212, 0.0212, TAG, verts=16))
join(p, "Serum_0")
c = [box("Case", col, (0, 0.03, 0), (0.3, 0.06, 0.16), METAL, bevel=0.008),
    box("Foam", col, (0, 0.062, 0), (0.28, 0.01, 0.14), FOAM),
    box("Lid", col, (0, 0.11, 0.09), (0.3, 0.16, 0.012), METAL, bevel=0.006, rot=(-0.35, 0, 0))]
join(c, "Case_0")
if os.environ.get("HARROW_EXPORT", "1") == "1":
    export_glb(col, "serum.glb")
print("serum done", len(col.objects))
