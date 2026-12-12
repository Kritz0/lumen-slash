shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
uniform vec2 size = vec2(2.6, 150.0);
uniform vec4 flash_col : source_color = vec4(1.0);
uniform float flash = 0.0;
varying vec3 op;
varying vec3 on;
void vertex() {
	op = VERTEX;
	on = NORMAL;
}
void fragment() {
	// dark deck like a jetty, thin light lines along its sides
	float side = size.x * 0.5 - abs(op.x);
	float line = 1.0 - smoothstep(0.012, 0.024, abs(side - 0.055));
	float u = op.x / size.x + 0.5;
	float streak = exp(-pow((u - 0.27) * 17.0, 2.0)) + 0.5 * exp(-pow((u - 0.8) * 30.0, 2.0));
	float f = clamp(flash, 0.0, 1.0);
	vec3 col = vec3(0.008, 0.018, 0.035) + vec3(0.03, 0.07, 0.12) * streak;
	col = mix(col, flash_col.rgb * 0.55, f);
	col = mix(col, mix(vec3(0.45, 0.8, 1.0), flash_col.rgb, f) * 1.6, line);
	float alpha = mix(0.9, 1.0, line);
	ALBEDO = col;
	ALPHA = alpha;
}
