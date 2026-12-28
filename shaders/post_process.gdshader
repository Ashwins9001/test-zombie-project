shader_type canvas_item;
// Full-screen "gritty film" pass drawn over the 3D view (under the HUD):
// colour grade (teal shadows / warm highlights, desaturated), film grain,
// vignette, slight chromatic aberration, plus gameplay feedback:
// damage flash, low-health pulse, toxic gas tint and a dead/spectating look.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float grain = 0.055;
uniform float vignette = 0.55;
uniform float aberration = 0.0012;
uniform float damage = 0.0;
uniform float low_health = 0.0;
uniform float toxic = 0.0;
uniform float dead = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = uv - 0.5;
	float ab = aberration * (1.0 + damage * 4.0 + toxic * 3.0);
	vec2 wobble = vec2(sin(TIME * 1.7 + uv.y * 9.0), cos(TIME * 1.3 + uv.x * 7.0)) * 0.003 * toxic;
	vec3 col;
	col.r = texture(screen_tex, uv + c * ab + wobble).r;
	col.g = texture(screen_tex, uv + wobble).g;
	col.b = texture(screen_tex, uv - c * ab + wobble).b;

	// Colour grade
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	float sat = 0.85 - low_health * 0.55 - dead * 0.8;
	col = mix(vec3(lum), col, clamp(sat, 0.0, 1.0));
	vec3 shadows = col * vec3(0.9, 1.0, 1.07);
	vec3 highlights = col * vec3(1.07, 1.0, 0.9);
	col = mix(shadows, highlights, smoothstep(0.15, 0.7, lum));

	// Vignette
	float v = smoothstep(0.95, 0.25, length(c * vec2(1.0, 0.85)) * (1.0 + vignette));
	col *= mix(1.0, v, 0.85);

	// Feedback
	float edge = smoothstep(0.2, 0.75, length(c));
	col = mix(col, vec3(0.5, 0.0, 0.0), edge * damage * 0.75);
	float pulse = 0.35 + 0.2 * sin(TIME * 6.0);
	col = mix(col, vec3(0.3, 0.0, 0.0), edge * low_health * pulse);
	col = mix(col, col * vec3(0.55, 1.15, 0.35) + vec3(0.02, 0.05, 0.0), toxic * 0.75);

	// Film grain
	float n = hash(uv * vec2(1920.0, 1080.0) + fract(TIME * 7.3) * 100.0) - 0.5;
	col += n * grain * (1.0 + dead);

	COLOR = vec4(col, 1.0);
}
