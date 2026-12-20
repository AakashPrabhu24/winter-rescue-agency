shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, fog_disabled;

uniform vec3 zenith_color : source_color = vec3(0.11, 0.35, 0.66);
uniform vec3 mid_color : source_color = vec3(0.37, 0.61, 0.85);
uniform vec3 horizon_color : source_color = vec3(0.81, 0.90, 0.97);
uniform vec3 ground_color : source_color = vec3(0.42, 0.50, 0.60);

uniform vec3 sun_dir = vec3(0.4, 0.6, -0.5);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.85);
uniform float sun_intensity : hint_range(0.0, 3.0) = 1.0;
uniform float sun_glow : hint_range(0.0, 2.5) = 0.85;

uniform vec3 moon_dir = vec3(-0.4, -0.6, 0.5);
uniform vec3 moon_color : source_color = vec3(0.76, 0.86, 1.0);
uniform float moon_intensity : hint_range(0.0, 2.0) = 0.0;

uniform float star_strength : hint_range(0.0, 1.5) = 0.0;
uniform float aurora_strength : hint_range(0.0, 1.0) = 0.0;
uniform float cloud_amount : hint_range(0.0, 1.0) = 0.45;
uniform vec3 cloud_lit_color : source_color = vec3(1.0, 0.98, 0.95);
uniform vec3 cloud_shadow_color : source_color = vec3(0.55, 0.66, 0.80);
uniform float time_sec = 0.0;
uniform float simple_web_mode = 0.0;

varying vec3 v_dir;

void vertex() {
	v_dir = normalize(VERTEX);
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.52;
	mat2 rot = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		v += a * noise2(p);
		p = rot * p * 2.07;
		a *= 0.48;
	}
	return v;
}

void fragment() {
	vec3 dir = normalize(v_dir);
	float h = dir.y;

	// Vertical atmospheric gradient: horizon -> mid -> zenith
	float t_mid = smoothstep(-0.04, 0.24, h);
	float t_zen = smoothstep(0.18, 0.82, h);
	vec3 sky = mix(horizon_color, mid_color, t_mid);
	sky = mix(sky, zenith_color, t_zen);

	// Soft tinted ground bounce below horizon
	if (h < 0.0) {
		sky = mix(horizon_color * 0.85, ground_color, smoothstep(0.0, -0.35, h));
	}

	// Atmospheric sun glow (Mie scattering) & crisp sun disc
	vec3 sdir = normalize(sun_dir);
	float sdot = max(dot(dir, sdir), 0.0);
	float sun_horizon_boost = 1.0 + (1.0 - clamp(abs(sdir.y) * 2.5, 0.0, 1.0)) * 0.9;
	float sun_halo = pow(sdot, 6.0) * 0.32 * sun_horizon_boost + pow(sdot, 48.0) * 0.58;
	float sun_disc = smoothstep(0.9986, 0.99945, sdot);
	float sky_mask = smoothstep(-0.08, 0.04, h);
	sky += sun_color * (sun_halo * sun_glow + sun_disc * 2.2) * sun_intensity * sky_mask;

	// Horizon evening/dawn band glow aligned toward sun azimuth
	float band = exp(-abs(h - 0.015) * 9.5);
	float az_glow = pow(max(dot(normalize(vec3(dir.x, 0.0, dir.z) + vec3(0.0001)), normalize(vec3(sdir.x, 0.0, sdir.z) + vec3(0.0001))), 0.0), 2.2);
	sky += sun_color * band * az_glow * sun_glow * 0.30 * smoothstep(-0.18, 0.12, sdir.y + 0.08);

	// Moon halo & crisp disc
	vec3 mdir = normalize(moon_dir);
	float mdot = max(dot(dir, mdir), 0.0);
	float moon_halo = pow(mdot, 16.0) * 0.16 + pow(mdot, 110.0) * 0.32;
	float moon_disc = smoothstep(0.9987, 0.99935, mdot);
	sky += moon_color * (moon_halo + moon_disc * 1.35) * moon_intensity * sky_mask;

	// Twinkling procedural stars (upper hemisphere)
	if (star_strength > 0.01 && h > 0.02) {
		vec2 s_uv = dir.xz / (h + 0.42) * 145.0;
		vec2 cell = floor(s_uv);
		vec2 local = fract(s_uv) - 0.5;
		float rnd = hash21(cell);
		if (rnd > 0.955) {
			float dist = length(local);
			float twinkle = 0.65 + 0.35 * sin(time_sec * (1.8 + fract(rnd * 37.0) * 3.0) + rnd * 91.0);
			float brightness = smoothstep(0.24, 0.02, dist) * twinkle * smoothstep(0.955, 0.999, rnd);
			vec3 star_tint = mix(vec3(0.80, 0.88, 1.0), vec3(1.0, 0.94, 0.82), fract(rnd * 19.0));
			sky += star_tint * brightness * star_strength * smoothstep(0.02, 0.25, h) * 1.65;
		}
	}

	// Subtle alpine winter aurora shimmer during deep night
	if (aurora_strength > 0.01 && h > 0.06 && h < 0.68) {
		if (simple_web_mode > 0.5) {
			float wave1 = sin(dir.x * 5.2 + time_sec * 0.22 + sin(dir.x * 2.1 + time_sec * 0.08) * 1.4);
			float band_y = smoothstep(0.24, 0.0, abs(h - (0.30 + wave1 * 0.06)));
			float curtains = smoothstep(0.25, 0.85, noise2(vec2(dir.x * 6.0 + time_sec * 0.05, dir.z * 2.2 - time_sec * 0.03)));
			float mask_n = smoothstep(-0.3, 0.45, -dir.z);
			vec3 aurora_col = mix(vec3(0.14, 0.88, 0.64), vec3(0.32, 0.48, 0.98), smoothstep(0.20, 0.48, h));
			sky += aurora_col * band_y * curtains * mask_n * aurora_strength * 0.34;
		} else {
			float wave1 = sin(dir.x * 5.2 + time_sec * 0.22 + fbm(vec2(dir.x * 2.1, time_sec * 0.04)) * 2.8);
			float band_y = smoothstep(0.24, 0.0, abs(h - (0.30 + wave1 * 0.06)));
			float curtains = smoothstep(0.32, 0.85, fbm(vec2(dir.x * 7.5 + time_sec * 0.05, dir.z * 2.5 - time_sec * 0.03)));
			float mask_n = smoothstep(-0.3, 0.45, -dir.z);
			vec3 aurora_col = mix(vec3(0.14, 0.88, 0.64), vec3(0.32, 0.48, 0.98), smoothstep(0.20, 0.48, h));
			sky += aurora_col * band_y * curtains * mask_n * aurora_strength * 0.34;
		}
	}

	// Soft drifting alpine clouds lit dynamically by sun/evening/moon
	if (cloud_amount > 0.01 && h > 0.015) {
		vec2 c_uv = dir.xz / (h + 0.20) * 1.35 + vec2(time_sec * 0.0085, time_sec * 0.0042);
		float horizon_fade = smoothstep(0.015, 0.20, h);
		if (simple_web_mode > 0.5) {
			float n = noise2(c_uv) * 0.72 + 0.14 * sin(c_uv.x * 2.3 + c_uv.y * 1.7 - time_sec * 0.02);
			float c_shape = smoothstep(0.56 - cloud_amount * 0.32, 0.84, n);
			float lit_factor = clamp(0.34 + 0.66 * pow(sdot, 1.4), 0.0, 1.0);
			vec3 c_col = mix(cloud_shadow_color, cloud_lit_color, lit_factor);
			sky = mix(sky, c_col, c_shape * horizon_fade * 0.68);
		} else {
			float n = fbm(c_uv);
			float n_detail = fbm(c_uv * 2.4 - vec2(time_sec * 0.011, 0.0));
			float c_shape = smoothstep(0.58 - cloud_amount * 0.32, 0.84, n * 0.72 + n_detail * 0.28);
			float lit_factor = clamp(0.32 + 0.68 * pow(sdot, 1.4) + 0.25 * n_detail, 0.0, 1.0);
			vec3 c_col = mix(cloud_shadow_color, cloud_lit_color, lit_factor);
			sky = mix(sky, c_col, c_shape * horizon_fade * 0.68);
		}
	}

	ALBEDO = clamp(sky, vec3(0.0), vec3(3.0));
}
