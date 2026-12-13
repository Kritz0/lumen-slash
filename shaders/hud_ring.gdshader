shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, cull_disabled, fog_disabled;

// the ring around the multiplier: faint all the way, bright as far as the next step is reached
uniform float progress : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 p = UV - 0.5;
	float r = length(p) * 2.0;
	float edge = fwidth(r);
	float ring = smoothstep(0.88 - edge, 0.88 + edge, r) * (1.0 - smoothstep(0.97 - edge, 0.97 + edge, r));
	float turn = fract(atan(p.x, -p.y) / TAU + 1.0);  // clockwise from the top
	ALBEDO = vec3(0.9, 0.95, 1.0);
	ALPHA = ring * mix(0.14, 0.7, step(turn, progress));
}
