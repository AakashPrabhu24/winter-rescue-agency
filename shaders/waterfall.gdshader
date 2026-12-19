shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

// Fast-scrolling layered waterfall foam shader for Godot 4
uniform sampler2D foam_texture : source_color, repeat_enable;
uniform sampler2D distort_normal : hint_normal, repeat_enable;
uniform vec4 tint_color : source_color = vec4(0.86, 0.95, 1.0, 1.0);
uniform vec4 core_blue : source_color = vec4(0.28, 0.62, 0.78, 0.92);
uniform float flow_speed = 0.85;
uniform float distort_strength = 0.045;
uniform float edge_fade : hint_range(0.0, 0.5) = 0.14;

void fragment() {
	vec2 d_uv = UV + vec2(0.0, -TIME * flow_speed * 0.4);
	vec2 dist = (texture(distort_normal, d_uv).rg * 2.0 - 1.0) * distort_strength;

	vec2 uv_fast = vec2(UV.x, UV.y - TIME * flow_speed) + dist;
	vec2 uv_slow = vec2(UV.x * 1.4 + 0.31, UV.y * 0.75 - TIME * flow_speed * 0.55) - dist * 0.6;

	vec4 s1 = texture(foam_texture, uv_fast);
	vec4 s2 = texture(foam_texture, uv_slow);
	float foam = clamp(max(s1.a, s2.a * 0.75) * 1.15, 0.0, 1.0);

	// Soft side/top/bottom alpha fade so waterfall blends seamlessly into river & splash mist
	float sx = smoothstep(0.0, edge_fade, UV.x) * smoothstep(0.0, edge_fade, 1.0 - UV.x);
	vec3 col = mix(core_blue.rgb, tint_color.rgb, foam);

	ALBEDO = col;
	EMISSION = tint_color.rgb * foam * 0.22;
	ROUGHNESS = mix(0.18, 0.62, foam);
	ALPHA = clamp((0.45 + 0.55 * foam) * mix(0.65, 1.0, sx), 0.0, 0.98);
}
