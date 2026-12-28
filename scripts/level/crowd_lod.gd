extends MultiMeshInstance3D
## Crowd level-of-detail: draws every FAR-AWAY enemy as one instance of a
## simple silhouette mesh inside a single MultiMesh.
##
## Why: a detailed enemy is ~100 small MeshInstance3D parts, i.e. ~100 draw
## calls. A horde of 30 in the distance would be ~3000 draw calls for figures a
## few pixels tall. A MultiMesh draws all its instances in ONE draw call; each
## instance only stores a transform (position/rotation/scale).
##
## Each enemy decides whether it is "far" (zombie.gd: lod_far, more than
## FAR_DISTANCE from the camera). Far enemies hide their detailed body; this
## node gathers their transforms every frame and writes them into the MultiMesh.

const Mat = preload("res://scripts/fx/materials.gd")
const MAX_INSTANCES := 96
const FAR_DISTANCE := 32.0

var _t := 0.0


func _ready() -> void:
	name = "CrowdLOD"
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _silhouette_mesh()
	mm.instance_count = MAX_INSTANCES
	mm.visible_instance_count = 0
	multimesh = mm
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	material_override = Mat.organic(Color(0.4, 0.42, 0.38), 0.3, 0.5, 0.6, 0.3, 700)


func _process(delta: float) -> void:
	_t += delta
	var n := 0
	for z in get_tree().get_nodes_in_group("zombies"):
		if n >= MAX_INSTANCES:
			break
		if not z.lod_far or z.is_dead():
			continue
		var s: float = z.scale_f
		# A little bob and sway so distant figures don't look frozen.
		var phase: float = _t * (2.0 + z.anim_speed * 1.6) + float(z.look_seed % 100)
		var bob: float = absf(sin(phase)) * 0.06 * clampf(z.anim_speed / 3.0, 0.0, 1.0)
		var basis := Basis(Vector3.UP, z.global_rotation.y) * Basis(Vector3.RIGHT, 0.25) * Basis(Vector3.FORWARD, sin(phase * 0.5) * 0.08)
		multimesh.set_instance_transform(n, Transform3D(basis.scaled(Vector3.ONE * s), z.global_position + Vector3.UP * bob))
		n += 1
	multimesh.visible_instance_count = n


## One merged mesh: torso, head, arms reaching forward and legs.
## SurfaceTool.append_from() copies each primitive in with a transform,
## so the result is a single surface = a single draw call per frame.
static func _silhouette_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var parts := [
		[_capsule(0.2, 0.7), Transform3D(Basis.IDENTITY.scaled(Vector3(1.1, 1.0, 0.75)), Vector3(0, 1.3, 0))], # torso
		[_sphere(0.12), Transform3D(Basis.IDENTITY, Vector3(0, 1.78, -0.05))], # head
		[_capsule(0.07, 0.65), Transform3D(Basis(Vector3.RIGHT, PI / 2.4), Vector3(-0.25, 1.45, -0.28))], # arms forward
		[_capsule(0.07, 0.65), Transform3D(Basis(Vector3.RIGHT, PI / 2.4), Vector3(0.25, 1.45, -0.28))],
		[_capsule(0.09, 0.9), Transform3D(Basis.IDENTITY, Vector3(-0.11, 0.47, 0))], # legs
		[_capsule(0.09, 0.9), Transform3D(Basis.IDENTITY, Vector3(0.11, 0.47, 0))],
	]
	for p in parts:
		st.append_from(p[0], 0, p[1])
	return st.commit()


static func _capsule(r: float, h: float) -> Mesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = 8
	m.rings = 2
	return m


static func _sphere(r: float) -> Mesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 8
	m.rings = 4
	return m
