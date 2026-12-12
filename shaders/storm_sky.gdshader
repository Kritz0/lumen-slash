shader_type sky;
uniform vec3 dark_col = vec3(0.01, 0.07, 0.07);
uniform vec3 light_col = vec3(0.42, 0.78, 0.74);
uniform vec3 haze_col = vec3(0.14, 0.40, 0.38);

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * noise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}
void sky() {
	vec3 d = EYEDIR;
	float h = abs(d.y);
	vec2 uv = d.xz / (h + 0.4);
	float c = fbm(uv * 0.8);
	float detail = fbm(uv * 2.4 + 4.0);
	float cover = smoothstep(0.30, 0.70, c * 0.85 + detail * 0.3);
	float lit = smoothstep(0.45, 0.95, detail + (1.0 - h) * 0.25);
	vec3 base = mix(haze_col * 0.8, dark_col, smoothstep(0.0, 0.7, h));
	vec3 cloud = mix(dark_col * 1.8, light_col, lit);
	vec3 col = mix(base, cloud, cover * smoothstep(0.0, 0.18, h));
	float sunk = pow(max(dot(normalize(d * vec3(1.0, 0.0, 1.0) + vec3(0.0, 0.0001, 0.0)), vec3(0.0, 0.0, -1.0)), 0.0), 24.0) * smoothstep(0.35, 0.0, h);
	col += light_col * 0.55 * sunk;
	COLOR = col;
}
