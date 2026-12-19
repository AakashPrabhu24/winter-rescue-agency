shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded;

// Subtle Fresnel rim pass applied as next_pass on shaded AI/characters
// Keeps original GLB albedo textures untouched while giving crisp figure-ground
// separation during alpine daylight, warm golden/evening sunsets, and blue night.
uniform vec3 rim_color : source_color = vec3(0.65, 0.82, 1.0);
uniform float rim_power : hint_range(1.0, 6.0) = 2.8;
uniform float rim_strength : hint_range(0.0, 2.0) = 0.42;

void fragment() {
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, rim_power);
	float upper_bias = clamp(NORMAL.y * 0.35 + 0.75, 0.35, 1.0);
	ALBEDO = rim_color * fresnel * rim_strength * upper_bias;
}
