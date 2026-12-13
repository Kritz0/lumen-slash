// One sheet of drifting fog across the track, see VolumetricFog. Several of them behind each other
// look like fog with depth: Godot's mobile renderer has no real volumetric fog.
// The track in front stays clear, so that blocks are easy to read; only its far end fogs over.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform vec4 color : source_color = vec4(0.4, 0.6, 1.0, 1.0);
uniform float density = 0.05;

varying vec3 world;

void vertex() {
	float depth = MODEL_MATRIX[3].z;
	// every sheet sways slowly on its own, so that the layers slide past each other
	VERTEX.x += sin(TIME * 0.11 + depth * 0.7) * 1.2;
	VERTEX.y += sin(TIME * 0.07 + depth * 1.3) * 0.35;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 at = world.xy * 0.09 + world.z * 0.037;
	// a slow warp bends the clouds, two layers drifting against each other shape them
	vec2 bend = vec2(texture(noise, at * 0.7 + vec2(TIME * 0.012, 0.0)).r,
		texture(noise, at * 0.7 - vec2(0.0, TIME * 0.015)).r) - 0.5;
	at += bend * 0.35;
	float puff = texture(noise, at + vec2(TIME * 0.022, TIME * 0.006)).r;
	puff *= texture(noise, at * 1.9 - vec2(TIME * 0.015, TIME * 0.019)).r;
	// bands of brighter and darker fog wander through, like light broken by it
	float glint = 0.7 + 0.6 * texture(noise, vec2(world.x * 0.11 + world.y * 0.05, world.z * 0.02) + vec2(TIME * 0.035, 0.0)).r;
	// soft towards the rim of the sheet, no hard line where it cuts the floor, gone close to the eyes
	float edge = 1.0 - smoothstep(0.55, 1.0, length(UV * 2.0 - 1.0));
	float floor_fade = smoothstep(-0.1, 1.4, world.y);
	float near_fade = smoothstep(1.5, 6.0, -VERTEX.z);
	float beside_track = smoothstep(1.6, 4.0, length((world.xy - vec2(0.0, 1.0)) * vec2(0.85, 1.0)));
	float clear = max(beside_track, smoothstep(22.0, 38.0, -world.z));
	ALBEDO = color.rgb * smoothstep(0.08, 0.6, puff) * glint * edge * floor_fade * near_fade * clear * density;
}
