// Weathered hard surface: the one material behind the modelled props,
// vehicles and station parts (Mat.weathered). The models have no UVs, so all
// the wear is procedural, projected in object space (it travels with the
// prop):
//   * roughness breakup: no surface is one flat mid-grey roughness;
//   * grime: blotches, heavier toward the bottom of the object, darkening the
//     colour and dulling the shine (and any clearcoat);
//   * edge wear: where the normal turns fast (the bevelled edges) paint chips
//     through to bare steel, bare metal polishes, other materials pale;
//   * micro-scratches: thin streaks in the roughness, only seen in highlights.
// Palette mode (vertex_palette): several flat-colour materials merged into one
// surface; colour comes from COLOR and (roughness, metallic, paint, clearcoat)
// from CUSTOM0, so a prop is one draw call instead of six or eight.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform bool vertex_palette = false;
uniform vec4 albedo : source_color = vec4(0.6, 0.6, 0.6, 1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.6;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float paint : hint_range(0.0, 1.0) = 0.0; // 1: chips show bare metal under it
uniform float clearcoat : hint_range(0.0, 1.0) = 0.0;
uniform vec3 emission : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
uniform float wear : hint_range(0.0, 1.0) = 0.4; // 0 factory clean .. 1 derelict
uniform float grime_height = 0.9; // metres from the object's base the dirt climbs
uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

varying vec3 obj_pos;
varying vec3 obj_nrm;
varying vec4 v_params; // roughness, metallic, paint, clearcoat

void vertex() {
	obj_pos = VERTEX;
	obj_nrm = NORMAL;
	v_params = vertex_palette ? CUSTOM0 : vec4(roughness, metallic, paint, clearcoat);
}

float tri(vec3 p, vec3 w) {
	return texture(noise_tex, p.zy).r * w.x + texture(noise_tex, p.xz).r * w.y + texture(noise_tex, p.xy).r * w.z;
}

void fragment() {
	vec3 base = vertex_palette ? COLOR.rgb : albedo.rgb;
	float rough = v_params.x;
	float metal = v_params.y;
	float pnt = v_params.z;
	vec3 n = normalize(obj_nrm);
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	float big = tri(obj_pos * 0.32, w);   // blotches ~3 m across
	float fine = tri(obj_pos * 1.9, w);   // breakup ~0.5 m
	// Curvature: how fast the normal turns per metre on screen. Flat panels
	// give 0, the bevels on box edges a lot, broad curves (a car roof) little.
	float curv = length(fwidth(NORMAL)) / max(length(fwidth(VERTEX)), 1e-4);
	float edge = smoothstep(4.0, 14.0, curv * (0.55 + fine)) * wear;
	float low = 1.0 - smoothstep(0.0, grime_height, obj_pos.y);
	float grime = clamp((big - 0.5) * 1.8 + low * 0.55 + (fine - 0.5) * 0.4, 0.0, 1.0) * wear;
	// Upward faces collect dust: lighter, flatter.
	float dust = smoothstep(0.6, 0.95, n.y) * smoothstep(0.45, 0.75, big) * wear * 0.5;
	vec3 col = base * mix(1.0, 0.5, grime * 0.75);
	col = mix(col, vec3(0.42, 0.4, 0.37), dust * 0.35);
	rough = rough + (fine - 0.5) * 0.22 + grime * 0.3 + dust * 0.2;
	// Edge wear.
	vec3 bare = vec3(0.58, 0.57, 0.55);
	col = mix(col, mix(min(col * 1.3 + 0.06, vec3(1.0)), bare, pnt), edge);
	metal = mix(metal, mix(metal, 1.0, pnt), edge);
	rough = mix(rough, mix(rough * 0.75, 0.32, pnt), edge);
	// Micro-scratches: streaks stretched along the dominant face's axis.
	vec2 sp = (w.y > 0.5) ? obj_pos.xz : ((w.x > w.z) ? obj_pos.zy : obj_pos.xy);
	float scr = smoothstep(0.78, 0.86, texture(noise_tex, sp * vec2(9.0, 0.6)).r);
	rough -= scr * 0.22 * max(metal, pnt) * (0.4 + wear);
	ALBEDO = col;
	ROUGHNESS = clamp(rough, 0.05, 1.0);
	METALLIC = clamp(metal, 0.0, 1.0);
	CLEARCOAT = v_params.w * (1.0 - grime) * (1.0 - edge);
	CLEARCOAT_ROUGHNESS = 0.12 + grime * 0.5;
	EMISSION = emission * emission_energy;
}
