shader_type fog;
// Smog: a thick, drifting layer of ash-brown haze hugging the streets.
// Used by a FogVolume box over the whole map (level.gd _add_smog). Two scales
// of 3D noise scroll with the wind; density fades out with height above
// `floor_y`, so the bottom few metres are soup and rooftops poke out of it.

uniform float density = 0.6;
uniform vec4 albedo : source_color = vec4(0.62, 0.56, 0.46, 1.0);
uniform vec4 emission : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float floor_y = 0.0;
uniform float height = 4.0;
uniform vec3 wind = vec3(0.9, 0.0, 0.35);
uniform sampler3D noise_tex;

void fog() {
	vec3 p = WORLD_POSITION;
	float n1 = texture(noise_tex, p * 0.025 + wind * TIME * 0.012).r;
	float n2 = texture(noise_tex, p * 0.09 - wind * TIME * 0.03).r;
	float n = n1 * 0.7 + n2 * 0.3;
	float h = 1.0 - smoothstep(0.0, height, p.y - floor_y);
	DENSITY = density * h * h * smoothstep(0.3, 0.7, n);
	ALBEDO = albedo.rgb;
	EMISSION = emission.rgb;
}
