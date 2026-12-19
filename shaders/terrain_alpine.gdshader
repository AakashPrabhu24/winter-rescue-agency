shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Optional Godot 4 triplanar slope-blended alpine snow + dark granite cliff shader
uniform sampler2D snow_albedo : source_color, repeat_enable;
uniform sampler2D snow_normal : hint_normal, repeat_enable;
uniform sampler2D rock_albedo : source_color, repeat_enable;
uniform sampler2D rock_normal : hint_normal, repeat_enable;
uniform float snow_scale = 0.04;
uniform float rock_scale = 0.06;
uniform float slope_threshold : hint_range(0.0, 1.0) = 0.66;
uniform float slope_blend : hint_range(0.01, 0.35) = 0.14;

varying vec3 world_pos;
varying vec3 world_norm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 triplanar_sample(sampler2D tex, vec3 p, vec3 n, float scale) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	return texture(tex, p.yz * scale).rgb * w.x
		 + texture(tex, p.xz * scale).rgb * w.y
		 + texture(tex, p.xy * scale).rgb * w.z;
}

void fragment() {
	float snow_mask = smoothstep(slope_threshold - slope_blend, slope_threshold + slope_blend, world_norm.y);
	vec3 s_col = triplanar_sample(snow_albedo, world_pos, world_norm, snow_scale);
	vec3 r_col = triplanar_sample(rock_albedo, world_pos, world_norm, rock_scale);
	vec3 s_nor = triplanar_sample(snow_normal, world_pos, world_norm, snow_scale);
	vec3 r_nor = triplanar_sample(rock_normal, world_pos, world_norm, rock_scale);

	ALBEDO = mix(r_col, s_col, snow_mask);
	NORMAL_MAP = mix(r_nor, s_nor, snow_mask);
	ROUGHNESS = mix(0.88, 0.72, snow_mask);
}
