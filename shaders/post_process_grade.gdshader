shader_type canvas_item;

// Fast GL Compatibility-safe cinematic post-processing overlay:
//   - Adaptive soft vignette (tightens in blizzards / night squalls)
//   - Procedural frosted-glass storm edge mist driven by wind/blizzard intensity
//   - Directional atmospheric light wash (warm golden-hour bloom / cool night haze)
//   - Subtle anti-banding film grain
//   - Avalanche dust impact flash & thermal/radio glitch scanlines

uniform float time_sec = 0.0;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.30;
uniform vec3 vignette_color : source_color = vec3(0.02, 0.03, 0.06);
uniform float storm_frost : hint_range(0.0, 1.0) = 0.08;
uniform vec3 frost_color : source_color = vec3(0.84, 0.91, 1.0);
uniform vec3 wash_color : source_color = vec3(1.0, 0.72, 0.42);
uniform float wash_strength : hint_range(0.0, 0.6) = 0.08;
uniform float grain_strength : hint_range(0.0, 0.1) = 0.018;
uniform float impact_flash : hint_range(0.0, 1.0) = 0.0;
uniform float glitch_strength : hint_range(0.0, 1.0) = 0.0;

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

void fragment() {
	vec2 uv = UV;
	vec2 centered = uv - 0.5;
	// Aspect-corrected radial distance (~0 center, ~0.71 corners)
	vec2 ac = centered * vec2(1.25, 1.0);
	float dist = length(ac);

	// 1. Soft cinematic vignette
	float vig = smoothstep(0.32, 0.88, dist) * vignette_strength;

	// 2. Procedural wind-swept frost & storm edge mist
	float frost_edge = smoothstep(0.40, 0.86, dist);
	float n1 = vnoise(uv * vec2(7.0, 4.5) + vec2(time_sec * 0.22, time_sec * 0.08));
	float n2 = vnoise(uv * vec2(16.0, 10.0) - vec2(time_sec * 0.38, -time_sec * 0.14));
	float frost_mask = frost_edge * clamp(n1 * 0.65 + n2 * 0.55 - 0.12, 0.0, 1.0) * storm_frost;

	// 3. Soft directional sky light wash / golden-hour bloom leak
	float top_glow = clamp(1.0 - uv.y * 1.45, 0.0, 1.0);
	float side_glow = clamp(1.0 - length(uv - vec2(0.22, 0.12)) * 1.15, 0.0, 1.0);
	float wash = (top_glow * 0.55 + side_glow * 0.65) * wash_strength;

	// 4. Subtle animated film grain (smooths fog & sky gradients)
	float grain = (hash21(uv * 540.0 + vec2(fract(time_sec * 3.7) * 97.0, fract(time_sec * 5.3) * 61.0)) - 0.5) * grain_strength;

	// 5. Radio / thermal glitch scanlines when mission modifier is active
	float glitch = 0.0;
	if (glitch_strength > 0.01) {
		float band = step(0.92, vnoise(vec2(floor(uv.y * 42.0), floor(time_sec * 11.0))));
		float scan = 0.5 + 0.5 * sin(uv.y * 320.0 + time_sec * 40.0);
		glitch = (band * 0.18 + scan * 0.04) * glitch_strength;
	}

	// Composite cleanly as single alpha-blended overlay
	vec3 col = vignette_color * vig;
	float alpha = vig;

	// Blend storm frost mist over vignette
	col = mix(col, frost_color, clamp(frost_mask * 0.92, 0.0, 1.0));
	alpha = max(alpha, frost_mask * 0.58);

	// Warm/cool atmospheric lens wash
	col = mix(col, wash_color, clamp(wash * 1.4, 0.0, 0.65));
	alpha = clamp(alpha + wash * 0.42, 0.0, 0.82);

	// Avalanche whiteout dust impact flash
	if (impact_flash > 0.005) {
		col = mix(col, vec3(0.92, 0.95, 1.0), impact_flash * 0.88);
		alpha = clamp(alpha + impact_flash * 0.68, 0.0, 0.90);
	}

	// Subtle film grain & glitch tint
	col += vec3(grain * 0.5);
	if (glitch > 0.001) {
		col = mix(col, vec3(0.32, 0.96, 0.86), glitch * 1.2);
		alpha = clamp(alpha + glitch, 0.0, 0.88);
	}

	COLOR = vec4(clamp(col, 0.0, 1.0), clamp(alpha, 0.0, 0.88));
}
