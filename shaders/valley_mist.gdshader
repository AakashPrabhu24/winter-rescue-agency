shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled;

// Ultra-soft drifting low-lying valley mist / fog bank billboard shader.
uniform sampler2D mist_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 mist_color : source_color = vec4(0.86, 0.90, 0.96, 0.22);
uniform float time_sec = 0.0;
uniform float drift_speed = 0.015;
uniform float fade_near = 18.0;
uniform float fade_far = 65.0;

void vertex() {
	// Keep plane upright while gently facing camera horizontally
	vec3 cam_pos = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 obj_pos = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 to_cam = cam_pos - obj_pos;
	to_cam.y = 0.0;
	if (length(to_cam) > 0.01) {
		to_cam = normalize(to_cam);
		vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), to_cam));
		mat4 bb = mat4(
			vec4(right * length(MODEL_MATRIX[0].xyz), 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
			vec4(to_cam * length(MODEL_MATRIX[2].xyz), 0.0),
			MODEL_MATRIX[3]
		);
		MODELVIEW_MATRIX = VIEW_MATRIX * bb;
	}
}

void fragment() {
	float tex_a = texture(mist_tex, UV).a;
	// Soft oval edge mask so mist cards never clip sharply
	vec2 d = (UV - 0.5) * 2.0;
	float edge = clamp(1.0 - dot(d, d), 0.0, 1.0);
	edge = edge * edge;

	// Subtle breathing shimmer
	float shimmer = 0.85 + 0.15 * sin(time_sec * 0.45 + UV.x * 4.0 + drift_speed * 20.0);

	// Distance fade so player never walks through a harsh flat plane
	float dist = length(VERTEX);
	float near_fade = smoothstep(fade_near, fade_far, dist);

	ALBEDO = mist_color.rgb;
	ALPHA = tex_a * edge * mist_color.a * shimmer * near_fade;
}
