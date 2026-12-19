shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

// Dual-scrolling animated glacial alpine water shader for Godot 4
uniform vec4 shallow_color : source_color = vec4(0.14, 0.42, 0.54, 0.85);
uniform vec4 deep_color : source_color = vec4(0.02, 0.13, 0.22, 0.96);
uniform vec4 foam_color : source_color = vec4(0.90, 0.96, 1.0, 1.0);
uniform sampler2D normal_map_a : hint_normal, repeat_enable;
uniform sampler2D normal_map_b : hint_normal, repeat_enable;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.75;
uniform vec2 scroll_a = vec2(0.0, 0.045);
uniform vec2 scroll_b = vec2(0.018, 0.032);
uniform float uv_scale = 1.0;
uniform float roughness_val : hint_range(0.0, 1.0) = 0.08;
uniform float fresnel_power : hint_range(1.0, 8.0) = 4.0;
uniform float foam_scroll_speed = 0.12;
uniform float foam_threshold : hint_range(0.0, 1.0) = 0.25;

void fragment() {
	vec2 uv_a = UV * uv_scale + TIME * scroll_a * (0.4 + COLOR.g);
	vec2 uv_b = UV * (uv_scale * 1.37) + TIME * scroll_b * (0.4 + COLOR.g);

	vec3 n1 = texture(normal_map_a, uv_a).rgb * 2.0 - 1.0;
	vec3 n2 = texture(normal_map_b, uv_b).rgb * 2.0 - 1.0;
	vec3 n_mix = normalize(vec3((n1.xy + n2.xy) * normal_strength, 1.0));

	// Fresnel reflection factor (glacial blue-teal absorption vs bright winter sky reflection)
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), fresnel_power);
	float shore_mask = COLOR.r;

	// Animated shoreline & ice-floe foam breakup using dual wave samples
	float wave_noise = (n1.x + n2.y) * 0.5 + 0.5;
	float foam_pulse = sin(TIME * 2.2 + UV.y * 8.0 + shore_mask * 12.0) * 0.12;
	float foam = smoothstep(foam_threshold, foam_threshold + 0.35, shore_mask + foam_pulse + (wave_noise - 0.5) * 0.32);

	vec3 water_col = mix(deep_color.rgb, shallow_color.rgb, clamp(shore_mask * 0.8 + fresnel * 0.45, 0.0, 1.0));
	water_col = mix(water_col, vec3(0.75, 0.86, 0.96), fresnel * 0.55);

	ALBEDO = mix(water_col, foam_color.rgb, foam * 0.9);
	NORMAL_MAP = n_mix * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = normal_strength;
	ROUGHNESS = mix(roughness_val, 0.55, foam);
	METALLIC = 0.05;
	SPECULAR = 0.75;
	ALPHA = mix(deep_color.a, 1.0, foam);
}
