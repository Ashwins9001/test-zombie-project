"""The crashed Long Night for Red Silence's start -> assets/models/long_night_wreck.glb

Takes the dropship hull from pod.glb (vehicles/space generators) and cuts a
doorway through its tail, where the cargo ramp (the chapter's start door)
drops, so you can see into the cargo bay from outside. level_builder.gd
(_crashed_ship) scales it x2 round the start room.
"""
import bpy, bmesh
from mathutils import Vector

ROOT = r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project"
col = bpy.data.collections.get("ShipWreck") or bpy.data.collections.new("ShipWreck")
if col.name not in bpy.context.scene.collection.children:
    bpy.context.scene.collection.children.link(col)
for ob in list(col.objects):
    bpy.data.objects.remove(ob, do_unlink=True)
before = set(bpy.data.objects)
bpy.ops.import_scene.gltf(filepath=ROOT + r"\assets\models\pod.glb")
ship = None
for o in [o for o in bpy.data.objects if o not in before]:
    if o.name.startswith("Dropship_0"):
        ship = o
    else:
        bpy.data.objects.remove(o, do_unlink=True)
for c in list(ship.users_collection):
    c.objects.unlink(ship)
col.objects.link(ship)
ship.name = ship.data.name = "LongNight_Wreck"
# The doorway: Godot's tail (+Z) is Blender -Y. Slice the faces along its
# edges, then drop the ones inside it.
bm = bmesh.new()
bm.from_mesh(ship.data)
HX, Z0, Z1, YC = 0.6, -0.8, 0.85, -9.4
for co, no in [((HX, 0, 0), (1, 0, 0)), ((-HX, 0, 0), (1, 0, 0)), ((0, 0, Z1), (0, 0, 1)), ((0, YC, 0), (0, 1, 0))]:
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=Vector(co), plane_no=Vector(no))
kill = [f for f in bm.faces if abs(f.calc_center_median().x) < HX and Z0 < f.calc_center_median().z < Z1 and f.calc_center_median().y < YC]
bmesh.ops.delete(bm, geom=kill, context="FACES")
bm.to_mesh(ship.data)
bm.free()
for o in bpy.context.selected_objects:
    o.select_set(False)
ship.select_set(True)
bpy.context.view_layer.objects.active = ship
bpy.ops.export_scene.gltf(filepath=ROOT + r"\assets\models\long_night_wreck.glb", export_format="GLB", use_selection=True, export_apply=True)
