shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform vec4 dust_color : source_color = vec4(0.90, 0.94, 0.98, 0.55);
uniform float noise_scale : hint_range(1.0, 10.0) = 3.6;
uniform float softness : hint_range(0.5, 4.0) = 1.9;
uniform float swirl_speed : hint_range(0.0, 3.0) = 0.85;

// Pure procedural hash + value noise + 3-octave FBM (ZERO PNG sprites!)
float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.55;
	mat2 rot = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	for (int i = 0; i < 3; i++) {
		v += amp * vnoise(p);
		p = rot * p * 2.05 + vec2(1.7, 9.2);
		amp *= 0.5;
	}
	return v;
}

void vertex() {
	// Camera-facing billboard preserving particle instance scale & rotation
	mat4 mv = mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = VIEW_MATRIX * mv;
}

void fragment() {
	vec2 centered = UV - vec2(0.5);
	float r = length(centered) * 2.0;
	// Smooth Gaussian-like radial envelope so edges are 100% invisible (never boxy!)
	float radial = clamp(1.0 - r, 0.0, 1.0);
	radial = pow(radial, softness);

	// Animated drifting volumetric turbulence
	vec2 flow = vec2(TIME * swirl_speed * 0.25, -TIME * swirl_speed * 0.18);
	float n = fbm(centered * noise_scale + flow + COLOR.rg * 3.1);
	float wisps = smoothstep(0.22, 0.88, n * 0.85 + radial * 0.35);

	float alpha = radial * wisps * dust_color.a * COLOR.a;
	// Slight soft fake-lit top-to-bottom gradient so puffs look fluffy & 3D
	float shade = mix(0.76, 1.08, clamp(UV.y * 1.1 + n * 0.25, 0.0, 1.0));
	ALBEDO = dust_color.rgb * COLOR.rgb * shade;
	ALPHA = clamp(alpha, 0.0, 0.82);
}
