extends RefCounted
## Shared material library. Materials are cached so hundreds of objects share a
## handful of materials (much faster to render).
##
## Surface materials use the CC0 photo-scanned textures from Poly Haven in
## assets/textures (colour + normal + roughness maps) with *world-space
## triplanar* mapping: the texture is projected by world position, so any box of
## any size gets correctly scaled bricks/concrete without UV unwrapping.

const TEX := "res://assets/textures/"

static var _cache := {}


## A photo-textured surface. `tile` = metres per texture repeat.
static func surface(tex_name: String, tile: float = 3.0, tint: Color = Color.WHITE, roughness: float = 1.0, metallic: float = 0.0) -> StandardMaterial3D:
	var key := "s|%s|%s|%s|%s|%s" % [tex_name, tile, tint, roughness, metallic]
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(TEX + tex_name + "_diff.jpg")
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = load(TEX + tex_name + "_nor.jpg")
	m.normal_scale = 1.2
	m.roughness_texture = load(TEX + tex_name + "_rough.jpg")
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.roughness = roughness
	m.metallic = metallic
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_triplanar_sharpness = 4.0
	m.uv1_scale = Vector3.ONE / tile
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_cache[key] = m
	return m


## A plain coloured material (paint, plastic, rubber...).
static func flat(color: Color, roughness: float = 0.8, metallic: float = 0.0) -> StandardMaterial3D:
	var key := "f|%s|%s|%s" % [color, roughness, metallic]
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	_cache[key] = m
	return m


## Glowing material (lit windows, bulbs, eyes, signs).
static func emissive(color: Color, energy: float = 2.0) -> StandardMaterial3D:
	var key := "e|%s|%s" % [color, energy]
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	_cache[key] = m
	return m


## Glowing, unlit and transparent (tracers, muzzle flashes, fire).
static func glow(color: Color, energy: float = 3.0, additive: bool = true) -> StandardMaterial3D:
	var key := "g|%s|%s|%s" % [color, energy, additive]
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = Color(color.r, color.g, color.b)
	m.emission_energy_multiplier = energy
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_cache[key] = m
	return m


## Car paint: glossy, slightly metallic, dirtied with the concrete roughness map.
static func paint(color: Color) -> StandardMaterial3D:
	var key := "p|%s" % color
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = 0.5
	m.roughness = 0.55
	m.roughness_texture = load(TEX + "concrete_wall_008_rough.jpg")
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / 2.0
	m.clearcoat_enabled = true
	m.clearcoat = 0.4
	m.clearcoat_roughness = 0.4
	_cache[key] = m
	return m


## Dark reflective glass.
static func glass() -> StandardMaterial3D:
	if _cache.has("glass"):
		return _cache["glass"]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.03, 0.035, 0.04)
	m.metallic = 0.9
	m.roughness = 0.08
	_cache["glass"] = m
	return m


## Vehicle glass you can see through: a dark tint, a sharp reflection on
## top (fresnel-ish via low roughness + specular), drawn from both sides so
## the driver sees it from inside the cab.
static func vehicle_glass() -> StandardMaterial3D:
	if _cache.has("vglass"):
		return _cache["vglass"]
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.1, 0.14, 0.17, 0.22)
	m.metallic = 0.0
	m.metallic_specular = 0.9
	m.roughness = 0.04
	m.rim_enabled = true # a brighter edge at grazing angles, like real glass
	m.rim = 0.4
	m.rim_tint = 0.2
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_cache["vglass"] = m
	return m


## A glass curtain wall for downtown towers: a generated texture of tinted
## panes (each slightly different, like real reflective glass) framed by dark
## steel mullions, one pane per 3.2 m x 3.6 m, mapped in world space like
## surface(). Shiny and partly metallic, so it picks up the sky by day.
static func curtain_wall(tint: Color) -> StandardMaterial3D:
	var key := "curtain%s" % tint
	if _cache.has(key):
		return _cache[key]
	var img := Image.create(64, 64, true, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for py in 2:
		for px in 2:
			var shade := rng.randf_range(0.75, 1.1)
			for y in 32:
				for x in 32:
					var edge := x < 2 or y < 3 or x > 29 # mullions and the floor band
					var v := 0.12 if edge else shade * (0.55 + 0.45 * float(y) / 32.0) # panes brighten towards the top (sky)
					img.set_pixel(px * 32 + x, py * 32 + y, Color(v, v, v))
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.albedo_color = tint
	m.metallic = 0.65
	m.roughness = 0.12
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(1.0 / 6.4, 1.0 / 7.2, 1.0 / 6.4)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_cache[key] = m
	return m


## Fabric / skin with procedural noise for texture variation and optional blood
## stains, used for characters. `blood` 0..1 controls how bloody it is.
static func organic(base: Color, variation: float, blood: float, roughness: float, rim: float = 0.0, seed_value: int = 0) -> StandardMaterial3D:
	var key := "o|%s|%s|%s|%s|%s|%s" % [base, variation, blood, roughness, rim, seed_value]
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.04
	noise.fractal_octaves = 4
	var albedo := NoiseTexture2D.new()
	albedo.width = 256
	albedo.height = 256
	albedo.seamless = true
	albedo.noise = noise
	var ramp := Gradient.new()
	ramp.set_color(0, base.darkened(variation))
	ramp.set_color(1, base.lightened(variation * 0.5))
	albedo.color_ramp = ramp
	m.albedo_texture = albedo
	var bump := NoiseTexture2D.new()
	bump.width = 256
	bump.height = 256
	bump.seamless = true
	bump.as_normal_map = true
	bump.bump_strength = 6.0
	var bump_noise := FastNoiseLite.new()
	bump_noise.seed = seed_value + 7
	bump_noise.frequency = 0.15
	bump.noise = bump_noise
	m.normal_enabled = true
	m.normal_texture = bump
	m.normal_scale = 0.6
	m.roughness = roughness
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * 2.0
	if blood > 0.0:
		# Detail layer: dark red stains masked by blotchy noise.
		var mask_noise := FastNoiseLite.new()
		mask_noise.seed = seed_value + 99
		mask_noise.frequency = 0.03
		var mask := NoiseTexture2D.new()
		mask.width = 256
		mask.height = 256
		mask.seamless = true
		mask.noise = mask_noise
		var mask_ramp := Gradient.new()
		var cut := 1.0 - blood * 0.55
		mask_ramp.offsets = PackedFloat32Array([0.0, cut, minf(cut + 0.05, 1.0)])
		mask_ramp.colors = PackedColorArray([Color.BLACK, Color.BLACK, Color.WHITE])
		mask.color_ramp = mask_ramp
		m.detail_enabled = true
		m.detail_mask = mask
		m.detail_albedo = _blood_texture()
		m.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		m.detail_uv_layer = BaseMaterial3D.DETAIL_UV_1
	if rim > 0.0:
		m.rim_enabled = true
		m.rim = rim
		m.rim_tint = 0.6
	_cache[key] = m
	return m


static func _blood_texture() -> Texture2D:
	if _cache.has("blood_tex"):
		return _cache["blood_tex"]
	var t := NoiseTexture2D.new()
	t.width = 128
	t.height = 128
	t.seamless = true
	var n := FastNoiseLite.new()
	n.frequency = 0.08
	t.noise = n
	var g := Gradient.new()
	g.set_color(0, Color(0.12, 0.01, 0.01))
	g.set_color(1, Color(0.35, 0.03, 0.02))
	t.color_ramp = g
	_cache["blood_tex"] = t
	return t


## Procedural soft round sprite (for particles, flashes, blood splats).
static func radial_texture(soft: float = 1.0) -> Texture2D:
	var key := "radial|%s" % soft
	if _cache.has(key):
		return _cache[key]
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, clampf(1.0 - soft, 0.0, 0.95), 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.6), Color(1, 1, 1, 0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	_cache[key] = t
	return t


## An irregular blood splat texture for ground decals.
static func splat_texture(variant: int) -> Texture2D:
	var key := "splat|%d" % variant
	if _cache.has(key):
		return _cache[key]
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + variant
	var noise := FastNoiseLite.new()
	noise.seed = variant
	noise.frequency = 0.06
	var blobs := []
	for i in 7:
		blobs.append([Vector2(rng.randf_range(30, 98), rng.randf_range(30, 98)), rng.randf_range(10, 30)])
	for y in size:
		for x in size:
			var p := Vector2(x, y)
			var v := 0.0
			for blob in blobs:
				v = maxf(v, 1.0 - p.distance_to(blob[0]) / float(blob[1]))
			v += noise.get_noise_2d(x, y) * 0.35
			var a := clampf(v * 3.0, 0.0, 1.0)
			img.set_pixel(x, y, Color(0.22 + 0.1 * v, 0.01, 0.01, a * 0.9))
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


# ---------------------------------------------------------------- weathering

## How worn each modelled set is (0 clean .. 1 derelict). Files not listed
## (characters, weapons, foliage, rock) keep their own materials.
const WEAR_BY_FILE := {"wrecks.glb": 0.95, "cars.glb": 0.45, "carrier.glb": 0.55,
	"rides.glb": 0.35, "station.glb": 0.3, "gunship.glb": 0.45, "ferris.glb": 0.75, "mars.glb": 0.5,
	"lifeguard.glb": 0.65, "cathedral.glb": 0.6}
## Surfaces the game finds by name to swap per instance (car paint, the
## carrier's glass, heli hull...): never merged away, still weathered.
const NAMED_SURFACES := ["Paint", "Glass", "Hull", "Lens", "Olive", "CliffSnow", "SerumGlow"]
const _GLASS_WORDS := ["Glass"]
const _PAINT_WORDS := ["Paint", "Teal", "Red", "Yellow", "Accent", "Hull", "White", "Warn", "Panel", "Armor"]
const _METAL_WORDS := ["Chrome", "Metal", "Trim", "Steel", "Lead"]
const _RUBBER_WORDS := ["Rubber", "Tire", "Tyre", "Pad"]
const _CHAR_WORDS := ["Burnt", "Corrosion", "Scorch", "Undercarriage"]

static var _weather_shader: Shader


static func _has_word(name: String, words: Array) -> bool:
	for w in words:
		if name.contains(w):
			return true
	return false


## PBR values for a flat glTF material, separated by what it is: paint is a
## dielectric with a clearcoat (it was 30-40% metallic), glass a smooth
## dielectric (it was up to 60% metallic), bare metal fully metallic, rubber
## and char rough. Returns [albedo, roughness, metallic, paint, clearcoat].
static func _pbr_of(name: String, m: BaseMaterial3D, wear: float) -> Array:
	var col := m.albedo_color
	var r := m.roughness
	var mt := m.metallic
	var pnt := 0.0
	var cc := 0.0
	if _has_word(name, _METAL_WORDS) or mt >= 0.7:
		mt = 1.0 if mt >= 0.7 or name.contains("Chrome") else maxf(mt, 0.6)
	elif _has_word(name, _RUBBER_WORDS):
		mt = 0.0
		r = maxf(r, 0.88)
	elif _has_word(name, _CHAR_WORDS):
		mt = minf(mt, 0.1)
		r = maxf(r, 0.9)
	elif _has_word(name, _PAINT_WORDS):
		mt = 0.0
		pnt = 1.0
		cc = clampf(0.7 - wear, 0.0, 0.5) # fresh paint shines; old paint has lost its coat
		r = clampf(r, 0.3, 0.9)
	return [col, r, mt, pnt, cc]


static func weather_noise() -> Texture2D:
	if _cache.has("wnoise"):
		return _cache["wnoise"]
	var fn := FastNoiseLite.new()
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.frequency = 0.012
	fn.fractal_octaves = 5
	fn.seed = 1337
	var t := NoiseTexture2D.new()
	t.width = 256
	t.height = 256
	t.seamless = true
	t.generate_mipmaps = true
	t.noise = fn
	_cache["wnoise"] = t
	return t


## One weathered material (see assets/shaders/weathered.gdshader), cached by
## its values so identical surfaces across every prop share it.
static func weathered(name: String, col: Color, rough: float, metal: float, pnt: float, cc: float, wear: float, palette: bool = false) -> ShaderMaterial:
	var key := "w|%s|%s|%.2f|%.2f|%.1f|%.2f|%.2f|%s" % [name, col, rough, metal, pnt, cc, wear, palette]
	if _cache.has(key):
		return _cache[key]
	if _weather_shader == null:
		_weather_shader = load("res://assets/shaders/weathered.gdshader")
	var m := ShaderMaterial.new()
	m.shader = _weather_shader
	m.resource_name = name
	m.set_shader_parameter("vertex_palette", palette)
	m.set_shader_parameter("albedo", col)
	m.set_shader_parameter("roughness", rough)
	m.set_shader_parameter("metallic", metal)
	m.set_shader_parameter("paint", pnt)
	m.set_shader_parameter("clearcoat", cc)
	m.set_shader_parameter("wear", wear)
	m.set_shader_parameter("noise_tex", weather_noise())
	_cache[key] = m
	return m


## A model's mesh with game materials: each opaque flat-colour surface gets
## the weathered shader with separated PBR values; the ones nothing looks up
## by name are merged into ONE palette surface (colour per vertex, PBR in
## CUSTOM0), so a wreck with seven material slots is two or three draw calls.
## Glass becomes a proper dielectric; glowing and see-through surfaces stay
## as they are. Files not in WEAR_BY_FILE come back unchanged.
static func weather_mesh(file: String, mesh: Mesh) -> Mesh:
	if not WEAR_BY_FILE.has(file) or mesh == null:
		return mesh
	var wear: float = WEAR_BY_FILE[file]
	var out := ArrayMesh.new()
	var pal_v := PackedVector3Array()
	var pal_n := PackedVector3Array()
	var pal_c := PackedColorArray()
	var pal_p := PackedFloat32Array()
	var pal_i := PackedInt32Array()
	for si in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(si)
		var src := mesh.surface_get_material(si)
		var name := src.resource_name if src else ""
		var bm := src as BaseMaterial3D
		var plain := bm != null and bm.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and bm.albedo_texture == null and not bm.emission_enabled
		if bm != null and _has_word(name, _GLASS_WORDS) and bm.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
			var g := flat(bm.albedo_color.darkened(0.2), 0.05, 0.0).duplicate() as StandardMaterial3D
			g.metallic_specular = 0.6
			g.resource_name = name
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			out.surface_set_material(out.get_surface_count() - 1, g)
			continue
		if not plain or arrays[Mesh.ARRAY_INDEX] == null or (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			out.surface_set_material(out.get_surface_count() - 1, src)
			continue
		var pbr := _pbr_of(name, bm, wear)
		if name in NAMED_SURFACES:
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			out.surface_set_material(out.get_surface_count() - 1, weathered(name, pbr[0], pbr[1], pbr[2], pbr[3], pbr[4], wear))
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var nrms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var base := pal_v.size()
		pal_v.append_array(verts)
		pal_n.append_array(nrms)
		var c: Color = pbr[0]
		for k in verts.size():
			pal_c.append(c)
			pal_p.append(pbr[1])
			pal_p.append(pbr[2])
			pal_p.append(pbr[3])
			pal_p.append(pbr[4])
		for k in idx.size():
			pal_i.append(idx[k] + base)
	if not pal_v.is_empty():
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = pal_v
		a[Mesh.ARRAY_NORMAL] = pal_n
		a[Mesh.ARRAY_COLOR] = pal_c
		a[Mesh.ARRAY_CUSTOM0] = pal_p
		a[Mesh.ARRAY_INDEX] = pal_i
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		out.surface_set_material(out.get_surface_count() - 1, weathered("Palette", Color.WHITE, 0.6, 0.0, 0.0, 0.0, wear, true))
	out.resource_name = mesh.resource_name
	return out
