shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
uniform vec3 tint : source_color = vec3(1.0, 0.1, 0.15);
uniform vec3 half_size = vec3(0.5);
varying vec3 pos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
// a thin wandering line with a soft halo
vec2 arc(vec2 p, float t, float scale) {
	vec2 warp = vec2(noise(p * 3.1 + vec2(t * 0.9, 0.0)), noise(p * 3.1 - vec2(0.0, t * 0.8))) - 0.5;
	float d = abs(noise(p * scale + warp * 1.6 + vec2(t * 0.12, -t * 0.09)) - 0.5);
	return vec2(1.0 - smoothstep(0.0, 0.035, d), 1.0 - smoothstep(0.0, 0.17, d));
}
void vertex() {
	pos = VERTEX;
}
instance uniform float shown = 1.0;
void fragment() {
	vec3 d = half_size - abs(pos);
	vec2 uv;
	vec2 rim;
	if (d.x <= d.y && d.x <= d.z) {
		uv = pos.zy + vec2(7.3 * sign(pos.x), 0.0);
		rim = d.zy;
	} else if (d.y <= d.z) {
		uv = pos.xz + vec2(0.0, 13.1 * sign(pos.y));
		rim = d.xz;
	} else {
		uv = pos.xy;
		rim = d.xy;
	}
	float edge = max(min(rim.x, rim.y), 0.0);
	float frame = exp(-edge * 22.0);
	float core = 1.0 - smoothstep(0.012, 0.028, edge);
	vec2 a = arc(uv, TIME, 1.5);
	vec2 b = arc(uv + vec2(31.7, 11.9), -TIME * 1.3, 2.9);
	float flicker = 0.7 + 0.3 * noise(vec2(TIME * 11.0, uv.x * 2.0 + uv.y));
	float near = 0.5 + 0.5 * exp(-edge * 3.5);
	float line = max(a.x, b.x * 0.55) * flicker * near;
	float halo = max(a.y, b.y * 0.6) * near;
	ALBEDO = tint * (0.18 + frame * 1.3 + line * 1.5 + halo * 0.35) + vec3(core * 0.75 + line * line * 0.4);
	ALPHA = clamp(0.2 + frame * 0.6 + line * 0.75 + halo * 0.2 + core, 0.0, 0.95) * shown;
}
