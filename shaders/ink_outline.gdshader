shader_type spatial;
// Ink outlines: the dark, hand-inked edge lines of the art style.
//
// Drawn on a full-screen quad (level.gd _add_ink) right after the opaque
// scene, before anything transparent (render_priority -100), so fire, glows
// and particles still sit on top of the lines. For every pixel we look at
// its neighbours' DEPTH and surface NORMAL (Sobel-style differences):
//   - a jump in distance  = an object's silhouette against what's behind it
//   - a turn in the normal = a crease or corner on the same object
// Either one draws ink. Lines fade out with distance so far-off buildings
// dissolve into the fog instead of turning into black noise.
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled, shadows_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D normal_tex : hint_normal_roughness_texture, filter_nearest;
uniform vec3 ink_color : source_color = vec3(0.02, 0.025, 0.035);
uniform float strength = 0.85;
uniform float thickness = 1.0;
uniform float fade_start = 8.0;
uniform float fade_end = 55.0;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0); // the 2x2 quad covers the whole screen
}

float lin_depth(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return -v.z / v.w;
}

void fragment() {
	vec2 px = thickness / VIEWPORT_SIZE;
	vec2 uv = SCREEN_UV;
	float d0 = lin_depth(uv, INV_PROJECTION_MATRIX);
	float d1 = lin_depth(uv + vec2(px.x, 0.0), INV_PROJECTION_MATRIX);
	float d2 = lin_depth(uv - vec2(px.x, 0.0), INV_PROJECTION_MATRIX);
	float d3 = lin_depth(uv + vec2(0.0, px.y), INV_PROJECTION_MATRIX);
	float d4 = lin_depth(uv - vec2(0.0, px.y), INV_PROJECTION_MATRIX);
	// Depth edge, relative to distance (so far objects don't all outline).
	float dd = (abs(d1 + d2 - 2.0 * d0) + abs(d3 + d4 - 2.0 * d0)) / max(d0, 0.5);
	float depth_edge = smoothstep(0.06, 0.2, dd);
	vec3 n0 = texture(normal_tex, uv).xyz * 2.0 - 1.0;
	vec3 n1 = texture(normal_tex, uv + vec2(px.x, 0.0)).xyz * 2.0 - 1.0;
	vec3 n3 = texture(normal_tex, uv + vec2(0.0, px.y)).xyz * 2.0 - 1.0;
	float normal_edge = smoothstep(0.35, 0.8, (1.0 - dot(n0, n1)) + (1.0 - dot(n0, n3)));
	float fade = 1.0 - smoothstep(fade_start, fade_end, d0);
	float sky = step(d0, 900.0); // no lines on the sky
	ALBEDO = ink_color;
	ALPHA = clamp(max(depth_edge, normal_edge * 0.7) * fade * sky * strength, 0.0, 1.0);
}
