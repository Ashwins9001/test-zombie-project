shader_type spatial;
// Animated finishes for guns (Gunsmith) and armour (Armory).
// The pattern lives in the mesh's own space (triplanar on the object), so it
// moves with the gun or the body instead of swimming as you turn.
//
// mode: 0 circuit (light pulses run along the traces)
//       1 lava (molten cracks flow and throb)
//       2 flames (fire licks upward)
//       3 galaxy (nebula drifts, stars twinkle)
//       4 aurora (bands of light ripple)
//       5 dark matter (a slow violet vortex)
//       6 plasma (crackling electric arcs)
//       7 hologram (scanlines, flicker, glowing rim)

uniform int mode = 0;
uniform vec3 color_a : source_color = vec3(0.2, 0.9, 1.0);
uniform vec3 color_b : source_color = vec3(0.6, 0.2, 1.0);
uniform float scale = 9.0;
uniform float speed = 1.0;
uniform float glow = 2.5;

varying vec3 obj_pos;
varying vec3 obj_nrm;

void vertex() {
	obj_pos = VERTEX;
	obj_nrm = NORMAL;
}

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

// One planar projection's pattern: albedo in rgb, emission strength in a.
vec4 pattern(vec2 uv, float t) {
	vec3 dark = vec3(0.025, 0.03, 0.04);
	if (mode == 0) { // circuit
		vec2 cell = floor(uv);
		vec2 f = fract(uv) - 0.5;
		float h = hash(cell);
		float line = h < 0.5 ? abs(f.y) : abs(f.x);
		float trace = smoothstep(0.07, 0.035, line);
		float pad = smoothstep(0.16, 0.11, length(f)) * step(0.3, h);
		float along = h < 0.5 ? uv.x : uv.y;
		float pulse = pow(0.5 + 0.5 * sin(along * 2.2 - t * 4.0 + h * 6.28), 8.0);
		float lit = max(trace, pad);
		vec3 c = mix(dark, color_a * 0.35, lit);
		return vec4(c, lit * (0.25 + 1.6 * pulse));
	}
	if (mode == 1) { // lava
		vec2 q = uv * 0.6 + vec2(0.0, t * 0.08);
		float n = fbm(q + fbm(q * 1.7 - t * 0.05));
		float crack = 1.0 - smoothstep(0.0, 0.06, abs(n - 0.5));
		float throb = 0.7 + 0.3 * sin(t * 2.0 + n * 9.0);
		vec3 crust = vec3(0.06, 0.045, 0.04) * (0.7 + n);
		vec3 c = mix(crust, mix(color_a, vec3(1.0, 0.95, 0.6), crack * crack), crack);
		return vec4(c, crack * throb * 1.6);
	}
	if (mode == 2) { // flames
		vec2 q = vec2(uv.x * 0.8, uv.y * 0.5 - t * 1.4);
		float n = fbm(q) + fbm(q * 2.1 + 3.0) * 0.5;
		float h = fract(uv.y * 0.18);
		float f = smoothstep(0.55, 0.95, n + (1.0 - h) * 0.35);
		vec3 c = mix(color_b, mix(color_a, vec3(1.0, 0.95, 0.7), f * f), f);
		return vec4(c, f * 1.8);
	}
	if (mode == 3) { // galaxy
		vec2 q = uv * 0.35 + vec2(t * 0.02, t * 0.013);
		float n1 = fbm(q * 1.3);
		float n2 = fbm(q * 1.1 + 7.0);
		vec3 c = vec3(0.01, 0.01, 0.03);
		c = mix(c, color_a, smoothstep(0.45, 0.8, n1));
		c = mix(c, color_b, smoothstep(0.5, 0.85, n2) * 0.8);
		vec2 sc = floor(uv * 3.0);
		float star = step(0.985, hash(sc)) * (0.5 + 0.5 * sin(t * 3.0 + hash(sc + 1.0) * 30.0));
		float sd = length(fract(uv * 3.0) - 0.5);
		c += vec3(1.0) * star * smoothstep(0.18, 0.0, sd);
		return vec4(c, 0.55 + star);
	}
	if (mode == 4) { // aurora
		float w = sin(uv.y * 0.9 + fbm(vec2(uv.x * 0.4, t * 0.25)) * 6.0 + t * 0.6);
		float band = smoothstep(0.2, 1.0, w);
		vec3 tint = mix(color_a, color_b, 0.5 + 0.5 * sin(uv.x * 0.3 + t * 0.4));
		vec3 c = mix(vec3(0.01, 0.02, 0.05), tint, band);
		return vec4(c, band * 1.3);
	}
	if (mode == 5) { // dark matter vortex
		vec2 p = fract(uv * 0.15) - 0.5;
		float r = length(p);
		float a = atan(p.y, p.x) + t * 0.4 + r * 9.0;
		float v = fbm(vec2(a * 1.5, r * 6.0 - t * 0.3));
		float veins = smoothstep(0.55, 0.75, v);
		vec3 c = mix(vec3(0.02, 0.01, 0.04), color_a, veins);
		return vec4(c, veins * 1.5);
	}
	if (mode == 6) { // plasma arcs
		vec2 q = uv * 0.7;
		float n = fbm(q + vec2(t * 0.9, -t * 0.7));
		float arc = 1.0 - smoothstep(0.0, 0.035, abs(fbm(q * 1.4 + n * 2.0 + t * 0.5) - 0.5));
		float flick = step(0.15, hash(vec2(floor(t * 14.0), 3.0)));
		vec3 c = mix(vec3(0.03, 0.03, 0.06), color_a, arc);
		return vec4(c, arc * (1.0 + flick) * 1.4);
	}
	// 7 hologram
	float scan = 0.5 + 0.5 * sin(uv.y * 14.0 - t * 6.0);
	float grid = max(smoothstep(0.92, 1.0, fract(uv.x)), smoothstep(0.92, 1.0, fract(uv.y)));
	float flick = 0.85 + 0.15 * hash(vec2(floor(t * 20.0), 1.0));
	vec3 c = color_a * (0.25 + 0.5 * scan) * flick;
	return vec4(c, (0.35 + grid + scan * 0.4) * flick);
}

void fragment() {
	float t = TIME * speed;
	vec3 n = abs(normalize(obj_nrm));
	n = pow(n, vec3(4.0));
	n /= (n.x + n.y + n.z);
	vec3 p = obj_pos * scale;
	vec4 px = pattern(p.yz, t);
	vec4 py = pattern(p.xz, t);
	vec4 pz = pattern(p.xy, t);
	vec4 v = px * n.x + py * n.y + pz * n.z;
	ALBEDO = v.rgb;
	EMISSION = v.rgb * v.a * glow;
	METALLIC = 0.55;
	ROUGHNESS = mode == 7 ? 0.15 : 0.32;
	if (mode == 7) {
		float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		EMISSION += color_a * fres * 2.0;
	}
}
