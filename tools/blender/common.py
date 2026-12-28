"""Shared helpers for the Dark Matter Blender asset scripts.

Run an asset script inside Blender (live through the MCP add-on, or headless:
blender --background --python tools/blender/gunship.py). Each script execs
this file first.

Coordinates: the helpers take GODOT coordinates (x right, y up, -z forward) and
convert them to Blender's (x right, z up, +y forward) with G(). The glTF
exporter turns Blender +Y into Godot -Z, so a model built "nose towards +Y"
here faces -Z (forward) in the game.
"""
import bpy
import bmesh
import math
import os
from mathutils import Vector, Matrix

PROJECT = os.environ.get("HARROW_PROJECT", r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project")
MODELS = os.path.join(PROJECT, "assets", "models")


def G(x, y, z):
    """Godot (x, y, z) -> Blender vector."""
    return Vector((x, -z, y))


def fresh_collection(name):
    """Empty (or create) a collection, link it to the scene and make it the
    only visible one, so each asset is built on a clean slate."""
    col = bpy.data.collections.get(name)
    if col is None:
        col = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(col)
    for ob in list(col.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    for c in bpy.context.scene.collection.children:
        c.hide_viewport = c is not col
        lc = bpy.context.view_layer.layer_collection.children.get(c.name)
        if lc:
            lc.exclude = c is not col
    for ob in list(bpy.context.scene.collection.objects): # the default cube, light, camera
        if ob.type == "MESH" and ob.name.startswith("Cube"):
            bpy.data.objects.remove(ob, do_unlink=True)
    return col


def material(name, color, rough=0.6, metal=0.0, emit=None, emit_strength=0.0, alpha=1.0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    if emit is not None:
        bsdf.inputs["Emission Color"].default_value = (*emit, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emit_strength
    if alpha < 1.0:
        bsdf.inputs["Alpha"].default_value = alpha
        try:
            m.surface_render_method = "BLENDED"
        except Exception:
            pass
    m.diffuse_color = (*color, alpha)
    return m


def mesh_object(name, bm, col, mat=None, smooth=False):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    col.objects.link(ob)
    if mat is not None:
        me.materials.append(mat)
    if smooth:
        for p in me.polygons:
            p.use_smooth = True
    return ob


def box(name, col, center, size, mat=None, bevel=0.0, rot=(0, 0, 0)):
    """Box from a Godot centre and Godot size (x, y, z)."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector((size[0], size[2], size[1])), verts=bm.verts)
    ob = mesh_object(name, bm, col, mat)
    ob.location = G(*center)
    ob.rotation_euler = (rot[0], -rot[2], rot[1]) # Godot euler (x, y, z) -> Blender (x, -z, y)
    if bevel > 0.0:
        add_bevel(ob, bevel)
    return ob


def add_bevel(ob, width, segments=2):
    mod = ob.modifiers.new("Bevel", "BEVEL")
    mod.width = width
    mod.segments = segments
    mod.limit_method = "ANGLE"
    return mod


def cylinder(name, col, a, b, r1, r2=None, mat=None, verts=16, cap=True):
    """Cylinder/cone between two Godot points."""
    r2 = r1 if r2 is None else r2
    pa, pb = G(*a), G(*b)
    d = pb - pa
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=cap, segments=verts, radius1=r1, radius2=r2, depth=d.length)
    ob = mesh_object(name, bm, col, mat, smooth=True)
    ob.location = (pa + pb) / 2.0
    ob.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    return ob


def sphere(name, col, center, radius, mat=None, scale=(1, 1, 1), segs=16):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=segs // 2, radius=radius)
    ob = mesh_object(name, bm, col, mat, smooth=True)
    ob.location = G(*center)
    ob.scale = (scale[0], scale[2], scale[1])
    return ob


def loft(name, col, sections, mat=None, ring=20, power=2.6, cap_start=True, cap_end=True, smooth=True, open_top=False):
    """Skin a tube through cross-sections. Each section (Godot coords) is
    (z, half_width, y_bottom, y_top) or (z, half_width, y_bottom, y_top, x_center).
    The ring is a superellipse |x/a|^p + |y/b|^p = 1: p = 2 is an ellipse,
    bigger p is boxier (armoured hulls ~2.5-4). open_top: only the lower half
    of each ring (a U-shaped trough whose rim is at y_top), no caps."""
    bm = bmesh.new()
    rings = []
    for s in sections:
        z, hw, yb, yt = s[:4]
        xc = s[4] if len(s) > 4 else 0.0
        cy = yt if open_top else (yb + yt) / 2.0
        hh = (yt - yb) if open_top else (yt - yb) / 2.0
        vs = []
        for i in range(ring + 1 if open_top else ring):
            t = (math.pi + math.pi * i / ring) if open_top else math.tau * i / ring
            c, sn = math.cos(t), math.sin(t)
            x = xc + hw * math.copysign(abs(c) ** (2.0 / power), c)
            y = cy + hh * math.copysign(abs(sn) ** (2.0 / power), sn)
            vs.append(bm.verts.new(G(x, y, z)))
        rings.append(vs)
    for a, b in zip(rings, rings[1:]):
        for i in range(ring if not open_top else ring):
            j = (i + 1) % len(a)
            bm.faces.new((a[i], a[j], b[j], b[i]))
    if open_top:
        cap_start = cap_end = False
    if cap_start:
        bm.faces.new(list(reversed(rings[0])))
    if cap_end:
        bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return mesh_object(name, bm, col, mat, smooth=smooth)


def poly_mesh(name, col, verts, faces, mat=None, smooth=False):
    """Mesh from Godot-space vertices and face index lists."""
    bm = bmesh.new()
    vs = [bm.verts.new(G(*v)) for v in verts]
    for f in faces:
        bm.faces.new([vs[i] for i in f])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return mesh_object(name, bm, col, mat, smooth)


def boolean(ob, cutter, op="DIFFERENCE"):
    mod = ob.modifiers.new("Bool", "BOOLEAN")
    mod.operation = op
    mod.object = cutter
    mod.solver = "EXACT"
    cutter.hide_viewport = True
    cutter.hide_render = True
    return mod


def apply_all(ob):
    bpy.context.view_layer.objects.active = ob
    for m in list(ob.modifiers):
        try:
            bpy.ops.object.modifier_apply(modifier=m.name)
        except RuntimeError: # a modifier that does nothing (disabled): drop it
            ob.modifiers.remove(m)


def join(objs, name):
    objs = [o for o in objs if o is not None]
    for o in objs:
        apply_all(o)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    # Bake rotation/scale into the mesh: games load the mesh alone.
    bpy.ops.object.select_all(action="DESELECT")
    objs[0].select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    objs[0].name = name
    objs[0].data.name = name
    # Origin back on the world origin (the model's ground point), not on
    # whichever part happened to be first.
    cur = bpy.context.scene.cursor.location.copy()
    bpy.context.scene.cursor.location = (0, 0, 0)
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    bpy.context.scene.cursor.location = cur
    return objs[0]


def mirror_x(ob):
    """Mirror a Godot-x-positioned part across the centreline (Blender x too)."""
    mod = ob.modifiers.new("MirrorX", "MIRROR")
    mod.use_axis = (True, False, False)
    return mod


def smart_uv(ob, angle=66.0):
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(angle), island_margin=0.02)
    bpy.ops.object.mode_set(mode="OBJECT")


def export_glb(col, filename):
    """Export one collection to assets/models/<filename> (modifiers applied)."""
    os.makedirs(MODELS, exist_ok=True)
    path = os.path.join(MODELS, filename)
    col.hide_viewport = False
    lc = bpy.context.view_layer.layer_collection.children.get(col.name)
    if lc:
        lc.exclude = False
    bpy.ops.object.select_all(action="DESELECT")
    for ob in [o for o in col.objects if o is not None]:
        if not ob.hide_render:
            ob.hide_viewport = False
            ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True,
        export_apply=True, export_yup=True, export_materials="EXPORT", export_animations=False)
    for ob in [o for o in col.objects if o is not None]:
        if ob.hide_render:
            ob.hide_viewport = True
    print("exported", path)
    return path


def frame_view(col):
    """Point the user's 3D viewports at the new asset."""
    for area in bpy.context.screen.areas if bpy.context.screen else []:
        if area.type == "VIEW_3D":
            for region in area.regions:
                if region.type == "WINDOW":
                    bpy.ops.object.select_all(action="DESELECT")
                    for ob in col.objects:
                        if not ob.hide_viewport:
                            ob.select_set(True)
                    with bpy.context.temp_override(area=area, region=region):
                        bpy.ops.view3d.view_selected()
                    space = area.spaces.active
                    space.shading.type = "MATERIAL"


def smooth_by_angle(ob, degrees=35.0):
    """Smooth shading, but keep edges sharper than `degrees` crisp."""
    for p in ob.data.polygons:
        p.use_smooth = True
    try:
        ob.data.set_sharp_from_angle(angle=math.radians(degrees))
    except Exception as e:
        print("smooth_by_angle:", e)
