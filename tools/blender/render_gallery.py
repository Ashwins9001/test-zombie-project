"""Render the README's model gallery -> docs/media/models/*.jpg

    blender --background --factory-startup --python tools/blender/render_gallery.py
    blender ... --python tools/blender/render_gallery.py -- wrecks_lods gunship

Each shot imports one or more of the game's .glb files into an empty scene,
keeps the named objects, lays them out in a row, and renders them in a simple
studio: the desert sky for light, a low warm sun, a cool fill and a dark floor.
These are the models as exported (flat PBR colours); in the game the
hard-surface ones also get the weathered shader (assets/shaders/).
"""
import math
import os
import sys

import bpy
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
MODELS = os.path.join(ROOT, "assets", "models")
OUT = os.path.join(ROOT, "docs", "media", "models")


def _all(prefixes):
    return lambda n: any(n == p or n.startswith(p + "__") or n.startswith(p + ".") for p in prefixes)


# name: (glb file, object filter, layout gap in m, camera yaw deg, pitch deg)
SHOTS = {
    "gunship": ("gunship", lambda n: "_LOD" not in n, None, -38, 14),
    "wrecks_lods": ("wrecks", lambda n: n.startswith("Wreck_1"), 0.6, -30, 12),
    "cars": ("cars", lambda n: "_LOD" not in n and n.count("_") <= 2, 1.2, -35, 14),
    "wrecks": ("wrecks", lambda n: n in ("Wreck_0", "Wreck_1", "Wreck_2"), 1.2, -35, 14),
    "mars": ("mars", lambda n: True, 1.0, -32, 16),
    "weapons": ("weapons", None, None, 90, 14),
    "heads": ("heads", None, None, -18, 14),
    "pod": ("pod", lambda n: n in ("Pod_Body", "Pod_Hatch"), 0.8, -40, 14),
    "cathedral": ("cathedral", lambda n: True, None, -30, 14),
    "long_night": ("long_night_wreck", lambda n: True, None, -40, 16),
    "listener": ("listener_head", lambda n: True, None, -25, 14),
}

GUNS = ["pistol", "revolver", "machine_pistol", "smg", "rifle", "ak47", "dmr", "shotgun",
        "auto_shotgun", "lmg", "sniper", "rocket", "chaingun", "sawcarbine"]


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_glb(name):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(MODELS, name + ".glb"))
    return [o for o in bpy.data.objects if o not in before]


def drop(objs, keep):
    for o in list(objs):
        if not keep(o):
            bpy.data.objects.remove(o, do_unlink=True)


def bounds(objs):
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for o in objs:
        if o.type != "MESH":
            continue
        for c in o.bound_box:
            w = o.matrix_world @ Vector(c)
            lo = Vector(map(min, lo, w))
            hi = Vector(map(max, hi, w))
    return lo, hi


def roots(objs):
    return [o for o in objs if o.parent is None or o.parent not in objs]


def row(groups, gap):
    """Line groups of objects up along X with `gap` metres between them, on the floor."""
    x = 0.0
    for g in groups:
        bpy.context.view_layer.update()
        lo, hi = bounds(g)
        shift = Vector((x - lo.x, -(lo.y + hi.y) / 2.0, -lo.z))
        for o in roots(g):
            o.location += shift
        x += (hi.x - lo.x) + gap


def studio():
    sc = bpy.context.scene
    for eng in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE", "CYCLES"):
        try:
            sc.render.engine = eng
            break
        except TypeError:
            continue
    if sc.render.engine == "CYCLES":
        sc.cycles.samples = 48
    sc.render.resolution_x, sc.render.resolution_y = 1280, 720
    sc.render.image_settings.file_format = "JPEG"
    sc.render.image_settings.quality = 88
    try:
        sc.view_settings.view_transform = "AgX"
        sc.view_settings.look = "AgX - Medium High Contrast"
    except TypeError:
        pass
    world = bpy.data.worlds.new("Studio")
    sc.world = world
    world.use_nodes = True
    nt = world.node_tree
    bg = next(n for n in nt.nodes if n.type == "BACKGROUND")
    env = nt.nodes.new("ShaderNodeTexEnvironment")
    env.image = bpy.data.images.load(os.path.join(ROOT, "assets", "textures", "desert_sky.hdr"))
    bg.inputs["Strength"].default_value = 0.45
    # The sky lights the scene; the camera sees a plain grey studio wall.
    lp = nt.nodes.new("ShaderNodeLightPath")
    mix = nt.nodes.new("ShaderNodeMixRGB")
    mix.inputs["Color2"].default_value = (0.32, 0.33, 0.36, 1)
    nt.links.new(env.outputs["Color"], mix.inputs["Color1"])
    nt.links.new(lp.outputs["Is Camera Ray"], mix.inputs["Fac"])
    nt.links.new(mix.outputs["Color"], bg.inputs["Color"])
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.2
    sun.data.color = (1.0, 0.86, 0.7)
    sun.data.angle = math.radians(3)
    sun.rotation_euler = (math.radians(62), 0, math.radians(-40))
    sc.collection.objects.link(sun)
    fill = bpy.data.objects.new("Fill", bpy.data.lights.new("Fill", "SUN"))
    fill.data.energy = 0.8
    fill.data.color = (0.6, 0.72, 1.0)
    fill.rotation_euler = (math.radians(70), 0, math.radians(150))
    sc.collection.objects.link(fill)
    bpy.ops.mesh.primitive_plane_add(size=400, location=(0, 0, 0))
    floor = bpy.context.active_object
    m = bpy.data.materials.new("Floor")
    m.use_nodes = True
    p = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    p.inputs["Base Color"].default_value = (0.05, 0.05, 0.055, 1)
    p.inputs["Roughness"].default_value = 0.55
    floor.data.materials.append(m)


def frame(objs, yaw, pitch, fov=32.0, margin=0.98):
    bpy.context.view_layer.update()
    lo, hi = bounds(objs)
    c = (lo + hi) / 2.0
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.angle = math.radians(fov)
    bpy.context.scene.collection.objects.link(cam)
    bpy.context.scene.camera = cam
    d = Vector((math.cos(math.radians(pitch)) * math.sin(math.radians(yaw)),
                math.cos(math.radians(pitch)) * math.cos(math.radians(yaw)),
                math.sin(math.radians(pitch))))
    cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    # Back the camera off until every bounding-box corner is inside the frame.
    corners = [Vector((x, y, z)) for x in (lo.x, hi.x) for y in (lo.y, hi.y) for z in (lo.z, hi.z)]
    aspect = 1280 / 720
    tan_h = math.tan(cam.data.angle / 2.0)
    tan_v = tan_h / aspect
    right = cam.rotation_euler.to_matrix() @ Vector((1, 0, 0))
    up = cam.rotation_euler.to_matrix() @ Vector((0, 1, 0))
    need = 0.0
    for k in corners:
        r = k - c
        need = max(need, abs(r.dot(right)) / tan_h + r.dot(d), abs(r.dot(up)) / tan_v + r.dot(d))
    cam.location = c + d * need * margin
    cam.data.clip_end = need * 10



def shot(name):
    files, keep, gap, yaw, pitch = SHOTS[name]
    reset()
    objs = []
    for f in files.split("|"):
        objs += import_glb(f)
    if name == "weapons":
        guns = [g for g in GUNS if g in bpy.data.objects]
        groups = []
        for g in guns:
            parts = [o for o in objs if o.name == g or (o.name.startswith(g + "__") and not o.name.endswith("__irons"))]
            groups.append(parts)
        drop(objs, lambda o: any(o in grp for grp in groups))
        # Two columns of guns, side on, muzzles to the right.
        z = 0.0
        for i, grp in enumerate(groups):
            bpy.context.view_layer.update()
            lo, hi = bounds(grp)
            col = i % 2
            shift = Vector((-(lo.x + hi.x) / 2, col * 1.6 - lo.y, -lo.z + (i // 2) * 0.3 + 0.05))
            for o in roots(grp):
                o.location += shift
        objs = [o for grp in groups for o in grp]
    elif name == "heads":
        heads = ["M_Head_0", "F_Head_0", "M_Head_1", "F_Head_1", "M_Head_2", "F_Head_2"]
        hair = ["H_Crop", "H_Ponytail", "H_Mohawk", "H_Bob", "H_Slick", "H_TwinTails"]
        beard = {"M_Head_0": "M_Head_0_Beard", "M_Head_1": "M_Head_1_Goatee"}
        keep_names = set(heads) | set(hair) | set(beard.values())
        groups = []
        for h, hr in zip(heads, hair):
            g = [o for o in objs if o.name == h or o.name == beard.get(h)
                 or (o.parent is not None and o.parent.name == h)]
            if hr in bpy.data.objects:
                g.append(bpy.data.objects[hr].copy())
                bpy.context.scene.collection.objects.link(g[-1])
            groups.append(g)
        keepset = {o for g in groups for o in g}
        drop(objs, lambda o: o in keepset or (o.parent in keepset))
        x = 0.0
        for g in groups:
            for o in roots(g):
                o.location.x += x
            x += 0.32
        objs = [o for g in groups for o in g]
    else:
        kept = [o for o in objs if keep(o.name) or (o.parent is not None and keep(o.parent.name))]
        drop(objs, lambda o: o in kept)
        objs = kept
        if gap is not None:
            if name == "wrecks_lods":
                order = sorted(roots(objs), key=lambda o: o.name)
                groups = [[o] for o in order]
            elif name == "cars":
                groups = [[o] + [h for h in objs if h.name == o.name + "_Hood"] for o in roots(objs) if not o.name.endswith("_Hood")]
                groups.sort(key=lambda g: g[0].name)
            elif name in ("mars", "astronaut", "wrecks", "pod"):
                groups = [[o] + [c for c in objs if c.parent == o] for o in roots(objs)]
                groups.sort(key=lambda g: g[0].name)
            else:
                groups = [objs]
            row(groups, gap)
            if name == "wrecks_lods":
                for o in order:
                    o.data.update()
    studio()
    frame([o for o in objs if o.type == "MESH"], yaw, pitch, margin=1.2 if name == "weapons" else 0.98)
    os.makedirs(OUT, exist_ok=True)
    bpy.context.scene.render.filepath = os.path.join(OUT, name + ".jpg")
    bpy.ops.render.render(write_still=True)
    print("[gallery] rendered", name)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for n in argv or list(SHOTS):
        try:
            shot(n)
        except Exception as e:  # one broken shot shouldn't stop the rest
            print("[gallery] FAILED", n, e)


main()
