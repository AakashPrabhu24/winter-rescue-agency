shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// Stylized wind-swaying white alpine grass & frosted winter foliage shader
// (GL Compatibility safe, lightweight vertex sway + soft sunlit translucency).
uniform vec3 root_color : source_color = vec3(0.58, 0.67, 0.78);
uniform vec3 tip_color : source_color = vec3(0.95, 0.97, 1.0);
uniform vec3 flower_color : source_color = vec3(0.84, 0.92, 1.0);
uniform float wind_speed = 1.65;
uniform float wind_strength = 0.22;
uniform float is_flower = 0.0;

varying float v_height;

void vertex() {
	// UV.y = 0 at root, 1 at tip (built bottom-to-top in WinterFoliage mesh)
	float h = clamp(1.0 - UV.y, 0.0, 1.0);
	v_height = h;
	vec3 world_pos = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float phase = world_pos.x * 0.23 + world_pos.z * 0.19;
	float gust = sin(TIME * wind_speed + phase) * 0.65 + sin(TIME * (wind_speed * 2.1) + phase * 1.7) * 0.35;
	float sway = gust * wind_strength * (h * h);
	VERTEX.x += sway;
	VERTEX.z += sway * 0.45;
}

void fragment() {
	vec3 col = mix(root_color, tip_color, smoothstep(0.05, 0.92, v_height));
	if (is_flower > 0.5) {
		col = mix(col, flower_color, smoothstep(0.65, 1.0, v_height));
	}
	ALBEDO = col;
	ROUGHNESS = 0.72;
	SPECULAR = 0.28;
	// Soft frosted rim lift so white blades glow delicately at golden hour & night
	BACKLIGHT = tip_color * 0.35;
}
