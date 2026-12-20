shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;
// A puddle on the PC (WetFx; phones keep puddle.gdshader): still water that mirrors what stands behind it (cars, trees,
// the barriers) and the sky where the screen has nothing to show, with rings from the raindrops. The engine's own
// screen-space reflections leave transparent surfaces out, so it finds them itself (water.gdshaderinc).
// INSTANCE_CUSTOM.r = depth, .g = seed.

#include "res://shaders/water.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float level = 1.0;
uniform float rain = 0.0;

varying float v_depth;
varying float v_seed;
varying vec3 v_w;

void vertex() {
	v_depth = INSTANCE_CUSTOM.r;
	v_seed = INSTANCE_CUSTOM.g;
	v_w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 q = (UV * 2.0 - 1.0) / (0.35 + 0.65 * level);
	float edge = length(q) + (w_noise(v_w.xz * 0.9 + v_seed * 17.0) - 0.5) * 0.5 + (w_noise(v_w.xz * 3.7) - 0.5) * 0.16;
	// deep in the middle, a film at the rim that lets the asphalt through
	float water = smoothstep(1.0, 0.62, edge) * clamp(level * 2.0, 0.0, 1.0);
	if (water < 0.01) {
		discard;
	}
	vec3 n = normalize(NORMAL);
	if (rain > 0.02) {
		vec2 s = w_ripple(v_w.xz * 2.6, TIME) * rain * 0.3;
		n = normalize(n + (VIEW_MATRIX * vec4(s.x, 0.0, s.y, 0.0)).xyz);
	}
	vec3 dir = reflect(-VIEW, n);
	vec4 hit = w_reflect(VERTEX, dir, FRAGCOORD.xy, PROJECTION_MATRIX, INV_PROJECTION_MATRIX, depth_tex, screen_tex);
	// water's own reflection (Schlick, 2 % face-on)
	float f = 0.02 + 0.98 * pow(1.0 - clamp(dot(n, VIEW), 0.0, 1.0), 5.0);
	float deep = clamp(v_depth, 0.0, 1.0);
	NORMAL = n;
	ALBEDO = vec3(0.016, 0.016, 0.015);
	ROUGHNESS = 0.04;
	METALLIC = 0.0;
	// 0.354: water's 2 %; none where the mirror shows something else than the sky
	SPECULAR = 0.354 * (1.0 - hit.a);
	EMISSION = hit.rgb * f * hit.a;
	// the more it mirrors, the less of the road shows through
	ALPHA = water * clamp(0.5 + 0.3 * deep + f, 0.0, 0.97);
}
