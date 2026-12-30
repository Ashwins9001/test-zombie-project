"""Game-ready audit of every exported model in assets/models.

Run headless:
  blender --background --factory-startup --python tools/blender/audit.py -- [file.glb ...]

For each mesh it reports triangles, material slots, UV layers, vertex colours,
loose vertices/edges, vertices a merge-by-distance would weld, zero-area faces
and back-to-back face pairs (two faces on the same vertices, facing opposite
ways: hidden geometry). Nothing is changed; the numbers go to stdout and to
build/asset_audit.json.
"""
import bpy
import bmesh
import json
import os
import sys

PROJECT = os.environ.get("HARROW_PROJECT", r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project")
MODELS = os.path.join(PROJECT, "assets", "models")
MERGE_DIST = 0.0001


def audit_mesh(ob):
    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    tris = sum(len(f.verts) - 2 for f in bm.faces)
    loose_v = sum(1 for v in bm.verts if not v.link_edges)
    loose_e = sum(1 for e in bm.edges if not e.link_faces)
    degenerate = sum(1 for f in bm.faces if f.calc_area() < 1e-8)
    seen = {}
    back_to_back = 0
    for f in bm.faces:
        key = frozenset(v.index for v in f.verts)
        if key in seen:
            if f.normal.dot(seen[key].normal) < -0.99:
                back_to_back += 1
        else:
            seen[key] = f
    before = len(bm.verts)
    res = bmesh.ops.find_doubles(bm, verts=bm.verts, dist=MERGE_DIST)
    doubles = len(res["targetmap"])
    bm.free()
    return {
        "tris": tris,
        "verts": before,
        "materials": len([m for m in me.materials if m]),
        "uv_layers": len(me.uv_layers),
        "colors": len(me.color_attributes),
        "loose_verts": loose_v,
        "loose_edges": loose_e,
        "degenerate_faces": degenerate,
        "back_to_back": back_to_back,
        "weldable_verts": doubles,
    }


def audit_file(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path)
    out = {}
    for ob in bpy.context.scene.objects:
        if ob.type == "MESH":
            out[ob.name] = audit_mesh(ob)
    return out


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    files = argv or sorted(f for f in os.listdir(MODELS) if f.endswith(".glb"))
    report = {}
    for f in files:
        report[f] = audit_file(os.path.join(MODELS, f))
        meshes = report[f]
        total = sum(m["tris"] for m in meshes.values())
        print("== %s: %d meshes, %d tris" % (f, len(meshes), total))
        for name, m in sorted(meshes.items(), key=lambda kv: -kv[1]["tris"]):
            flags = [k + "=" + str(m[k]) for k in ("loose_verts", "loose_edges", "degenerate_faces", "back_to_back", "weldable_verts") if m[k]]
            print("   %-28s tris=%6d mats=%d uv=%d col=%d %s" % (name, m["tris"], m["materials"], m["uv_layers"], m["colors"], " ".join(flags)))
    os.makedirs(os.path.join(PROJECT, "build"), exist_ok=True)
    with open(os.path.join(PROJECT, "build", "asset_audit.json"), "w") as fh:
        json.dump(report, fh, indent=1)


main()
