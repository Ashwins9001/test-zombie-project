shader_type spatial;
// Infrared sight: drawn as an extra pass (material_overlay) on top of every
// enemy - and teammates - while the thermal sight is on. Additive white heat,
// strongest where the surface faces you, so bodies glow like a heat signature
// and the post-process maps them to white-hot.
render_mode unshaded, blend_add, cull_back, depth_draw_never, fog_disabled, shadows_disabled;

uniform float heat = 1.0;

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float core = 0.55 + 0.45 * facing;
	ALBEDO = vec3(1.4, 1.25, 1.05) * core * heat;
}
