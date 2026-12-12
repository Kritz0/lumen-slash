shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform vec3 tint : source_color = vec3(0.1, 0.5, 1.0);
uniform float offset = 0.0;
uniform float depth = 60.0;
varying float twinkle;
void vertex() {
	vec3 p = INSTANCE_CUSTOM.xyz;
	p.z = mod(p.z + offset, depth) - depth + 4.0;
	p.x += sin(TIME * 0.4 + p.y * 3.0) * 0.12;
	p.y += sin(TIME * 0.31 + p.x * 2.0) * 0.08;
	twinkle = 0.55 + 0.45 * sin(TIME * (1.0 + fract(INSTANCE_CUSTOM.x * 7.3) * 3.0) + INSTANCE_CUSTOM.z);
	mat3 facing = inverse(mat3(MODEL_MATRIX)) * mat3(INV_VIEW_MATRIX);
	VERTEX = p + facing * vec3(VERTEX.xy * INSTANCE_CUSTOM.w, 0.0);
}
void fragment() {
	float d = length(UV - 0.5) * 2.0;
	ALBEDO = mix(tint, vec3(1.0), 0.55) * 1.4;
	ALPHA = smoothstep(1.0, 0.1, d) * twinkle;
}
