shader_type spatial;
render_mode unshaded, cull_back;
uniform vec4 tint : source_color = vec4(1.0, 0.1, 0.16, 1.0);
instance uniform float shown = 1.0;
void fragment() {
	if (shown < 1.0 && fract(dot(FRAGCOORD.xy, vec2(0.7548777, 0.5698403))) >= shown) {
		discard;
	}
	vec3 n = normalize(NORMAL);
	vec3 r = reflect(-VIEW, n);
	float facing = clamp(dot(n, VIEW), 0.0, 1.0);
	vec3 base = tint.rgb;
	vec3 col = base * (0.1 + 0.3 * smoothstep(-0.3, 0.9, r.y) + 0.22 * facing);
	col += vec3(pow(max(dot(r, normalize(vec3(-0.45, 0.7, 0.55))), 0.0), 45.0) * 0.8);
	col += base * pow(max(dot(r, normalize(vec3(0.75, 0.15, 0.45))), 0.0), 10.0) * 0.45;
	col += mix(base, vec3(1.0), 0.3) * pow(1.0 - facing, 4.0) * 0.3;
	ALBEDO = col;
}
