shader_type canvas_item;
// Full-screen pass drawn over the 3D view (under the HUD). This is where
// most of the game's look comes from - "inked rust": an etched, painted
// graphic-novel grade rather than plain realism.
//
//   grade      crushed ink-blue shadows, sickly bone-coloured mids, highlights
//              that bloom towards amber; low saturation except the Bloom's teal
//   paint      a cheap 5-tap "brush" blur mixed back in where the image is flat,
//              so surfaces look painted while edges stay crisp
//   dither     an ordered 4x4 Bayer dither + colour posterize (lo-fi option,
//              strength `lofi`; 0 = off) for that grimy low-res horror feel
//   grain, vignette, chromatic aberration (film options)
//   feedback   damage flash, low-health pulse, toxic gas tint, dead/spectating
//   thermal    the infrared sight (Y): luminance mapped to a white-hot thermal
//              palette; enemies wear a bright overlay (thermal.gdshader), so
//              they read as glowing figures through the smog
//   static     pocket-radio interference when enemies are close: scanline
//              tearing and snow (strength `interference`)
//   heat       desert heat shimmer near the horizon (daylight chapters)

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float grain = 0.055;
uniform float vignette = 0.55;
uniform float aberration = 0.0012;
uniform float damage = 0.0;
uniform float low_health = 0.0;
uniform float toxic = 0.0;
uniform float dead = 0.0;
uniform float thermal = 0.0;
uniform float interference = 0.0;
uniform float lofi = 0.35;
uniform float paint = 0.6;
uniform float heat = 0.0;
uniform float daylight = 0.0;
uniform vec3 shadow_tint = vec3(0.78, 0.9, 1.12);
uniform vec3 highlight_tint = vec3(1.12, 1.0, 0.84);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

float bayer4(vec2 p) {
	int x = int(mod(p.x, 4.0));
	int y = int(mod(p.y, 4.0));
	int i = x + y * 4;
	float m[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return m[i] / 16.0 - 0.5;
}

vec3 thermal_palette(float t) {
	// cold black-blue -> purple -> red -> orange -> yellow -> white-hot
	vec3 c = mix(vec3(0.02, 0.02, 0.08), vec3(0.25, 0.05, 0.45), smoothstep(0.0, 0.25, t));
	c = mix(c, vec3(0.85, 0.1, 0.15), smoothstep(0.25, 0.5, t));
	c = mix(c, vec3(1.0, 0.55, 0.05), smoothstep(0.5, 0.7, t));
	c = mix(c, vec3(1.0, 0.95, 0.4), smoothstep(0.7, 0.85, t));
	return mix(c, vec3(1.0), smoothstep(0.85, 1.0, t));
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = uv - 0.5;
	vec2 px = SCREEN_PIXEL_SIZE;

	// Interference: horizontal tearing on random scanline bands.
	float band = step(0.985 - interference * 0.06, hash(vec2(floor(uv.y * 90.0), floor(TIME * 20.0))));
	uv.x += band * (hash(vec2(TIME, uv.y)) - 0.5) * 0.04 * interference;
	// Heat shimmer: strongest in the middle band of the screen (the horizon).
	float hb = heat * (1.0 - smoothstep(0.0, 0.25, abs(uv.y - 0.46)));
	uv += vec2(sin(uv.y * 160.0 + TIME * 5.0), cos(uv.x * 90.0 + TIME * 3.0)) * 0.0015 * hb;
	vec2 wobble = vec2(sin(TIME * 1.7 + uv.y * 9.0), cos(TIME * 1.3 + uv.x * 7.0)) * 0.003 * toxic;

	float ab = aberration * (1.0 + damage * 4.0 + toxic * 3.0 + interference * 3.0);
	vec3 col;
	col.r = texture(screen_tex, uv + c * ab + wobble).r;
	col.g = texture(screen_tex, uv + wobble).g;
	col.b = texture(screen_tex, uv - c * ab + wobble).b;

	// Paint: blend towards a small blur where neighbours agree (flat areas),
	// keep the sharp original on edges.
	if (paint > 0.0) {
		vec3 a = texture(screen_tex, uv + vec2(px.x * 2.0, px.y)).rgb;
		vec3 b = texture(screen_tex, uv - vec2(px.x * 2.0, px.y)).rgb;
		vec3 d = texture(screen_tex, uv + vec2(-px.x, px.y * 2.0)).rgb;
		vec3 e = texture(screen_tex, uv + vec2(px.x, -px.y * 2.0)).rgb;
		vec3 avg = (a + b + d + e + col) * 0.2;
		float var_ = length(a - b) + length(d - e);
		col = mix(col, avg, paint * (1.0 - smoothstep(0.03, 0.18, var_)));
	}

	float lum = dot(col, vec3(0.299, 0.587, 0.114));

	// Grade: desaturate, but let strong teal (the Bloom) and reds keep colour.
	float teal = smoothstep(0.08, 0.3, col.g + col.b * 0.6 - col.r * 1.6);
	float red = smoothstep(0.1, 0.35, col.r - max(col.g, col.b) * 1.1);
	float sat = mix(0.62, 0.92, daylight) - low_health * 0.5 - dead * 0.8;
	sat = clamp(sat + (teal + red) * 0.35, 0.0, 1.2);
	col = mix(vec3(lum), col, sat);
	col = mix(col * shadow_tint, col * highlight_tint, smoothstep(0.12, 0.65, lum));
	// Crush the deep shadows towards ink (a gentle S-curve on the low end).
	col = mix(col * col * 1.8, col, smoothstep(0.0, 0.22, lum));

	// Thermal sight.
	if (thermal > 0.0) {
		float heatv = clamp(pow(lum, 0.8) * 1.15, 0.0, 1.0);
		vec3 th = thermal_palette(heatv);
		th += (hash(floor(uv * vec2(480.0, 270.0)) + floor(TIME * 24.0)) - 0.5) * 0.08; // sensor noise
		th *= 0.92 + 0.08 * sin(uv.y * 540.0); // scanlines
		col = mix(col, th, thermal);
	}

	// Vignette.
	float v = smoothstep(0.95, 0.25, length(c * vec2(1.0, 0.85)) * (1.0 + vignette));
	col *= mix(1.0, v, 0.85);

	// Feedback.
	float edge = smoothstep(0.2, 0.75, length(c));
	col = mix(col, vec3(0.5, 0.0, 0.0), edge * damage * 0.75);
	float pulse = 0.35 + 0.2 * sin(TIME * 6.0);
	col = mix(col, vec3(0.3, 0.0, 0.0), edge * low_health * pulse);
	col = mix(col, col * vec3(0.55, 1.15, 0.35) + vec3(0.02, 0.05, 0.0), toxic * 0.75);

	// Static snow.
	float snow = hash(uv * vec2(640.0, 360.0) + fract(TIME * 13.7) * 50.0);
	col = mix(col, vec3(snow), interference * 0.18 + band * interference * 0.3);

	// Lo-fi dither + posterize.
	if (lofi > 0.0) {
		float levels = mix(48.0, 14.0, lofi);
		vec3 q = floor(col * levels + 0.5 + bayer4(FRAGCOORD.xy) * lofi) / levels;
		col = mix(col, q, lofi);
	}

	// Film grain.
	float n = hash(uv * vec2(1920.0, 1080.0) + fract(TIME * 7.3) * 100.0) - 0.5;
	col += n * grain * (1.0 + dead);

	COLOR = vec4(col, 1.0);
}
