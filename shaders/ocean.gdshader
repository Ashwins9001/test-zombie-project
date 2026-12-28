shader_type spatial;
// The sea off the beach chapter (level_builder._ocean). A big subdivided
// plane: gentle rolling swell in the vertex shader (two crossing sine waves),
// a scrolling noise normal for small chop, deep/shallow colour by view angle
// (fresnel: water looks darker looking straight down, brighter and more
// reflective at grazing angles), and white foam on the swell near the shore.
render_mode cull_disabled, depth_draw_always;

uniform vec3 deep : source_color = vec3(0.02, 0.16, 0.22);
uniform vec3 shallow : source_color = vec3(0.1, 0.42, 0.46);
uniform float shore_x = 0.0;
uniform sampler2D chop : hint_normal, filter_linear_mipmap, repeat_enable;

varying vec3 world;
varying float crest;

float swell(vec2 p, float t) {
	return sin(p.x * 0.11 + t * 0.9) * 0.22 + sin(p.y * 0.07 - p.x * 0.05 + t * 0.6) * 0.16;
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = swell(world.xz, TIME);
	VERTEX.y += h;
	crest = h;
	// Normal from the slope of the swell (finite differences).
	float e = 0.5;
	float hx = swell(world.xz + vec2(e, 0.0), TIME) - h;
	float hz = swell(world.xz + vec2(0.0, e), TIME) - h;
	NORMAL = normalize(vec3(-hx / e, 1.0, -hz / e));
}

void fragment() {
	vec2 uv = world.xz * 0.05;
	vec3 n1 = texture(chop, uv + vec2(TIME * 0.02, TIME * 0.013)).xyz;
	vec3 n2 = texture(chop, uv * 1.7 - vec2(TIME * 0.017, -TIME * 0.021)).xyz;
	NORMAL_MAP = normalize(mix(n1, n2, 0.5));
	NORMAL_MAP_DEPTH = 0.6;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 col = mix(deep, shallow, 0.35 + fres * 0.65);
	// Foam: on the crests, strongest within ~25 m of the shore.
	float near = clamp(1.0 - (shore_x - world.x) / 25.0, 0.0, 1.0);
	float foam = smoothstep(0.18, 0.34, crest) * 0.6 + near * smoothstep(0.0, 0.3, crest + 0.2) * 0.8;
	foam *= 0.6 + 0.4 * n1.x;
	ALBEDO = mix(col, vec3(0.92, 0.95, 0.95), clamp(foam, 0.0, 1.0));
	ROUGHNESS = mix(0.04, 0.6, clamp(foam, 0.0, 1.0));
	METALLIC = 0.2;
	SPECULAR = 0.7;
}
