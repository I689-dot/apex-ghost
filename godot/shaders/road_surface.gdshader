shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;
// The paved surfaces on the PC (SpaLook._road_shader): the scanned asphalt laid from above in world space, its repeat
// broken up, and the water on it. One opaque pass where a StandardMaterial3D (the scan projected from three sides) and
// the ground-detail pass over it were two; opaque, so the engine's screen-space reflections see the wet road.
//
// Wet asphalt after Lagarde ("Water drop 3b: physically based wet surfaces", as Lexpartizan's Godot_rain_shader, MIT, uses
// it): water in the pores traps light, so a rough surface darkens; the film over it is smooth and takes the normal's grain
// away. It gathers low first: between the stones, then in shallow pools; the road dries the other way round.

#include "res://shaders/water.gdshaderinc"

global uniform float track_wet;
global uniform float track_rain;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// occlusion, roughness, metal
uniform sampler2D arm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
// the surface's albedo over the scan's mean, and that mean's brightness
uniform vec3 gain = vec3(1.0);
uniform float tex_mean = 0.0138;
uniform float tile_m = 2.0;
// how much the wear and weather of years vary the tone over tens of metres
uniform float macro = 0.16;

// shares of full wetness: where the stones' gaps fill, and where shallow pools stand
const float FILM_FROM = 0.25;
const float POOL_FROM = 0.55;
// what is left of the dry albedo when the pores are full
const float SOAKED = 0.42;
// raindrop rings are drawn this near (m): further off they are smaller than a pixel
const float RING_M = 35.0;

varying vec3 v_w;
varying vec3 v_n;

void vertex() {
	v_w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_n = mat3(MODEL_MATRIX) * NORMAL;
}

void fragment() {
	vec2 p = v_w.xz;
	float far = distance(v_w, CAMERA_POSITION_WORLD);
	// two laps of the scan, turned and of another size, each showing in its own patches: no grid of repeats
	vec2 uv1 = p / tile_m;
	vec2 uv2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p / (tile_m * 1.37) + 0.41;
	float patches = smoothstep(0.35, 0.65, w_noise(p / 3.1));
	vec3 alb = mix(texture(albedo_tex, uv1).rgb, texture(albedo_tex, uv2).rgb, patches);
	vec3 arm = mix(texture(arm_tex, uv1).rgb, texture(arm_tex, uv2).rgb, patches);
	vec2 n1 = texture(normal_tex, uv1).xy * 2.0 - 1.0;
	vec2 n2 = texture(normal_tex, uv2).xy * 2.0 - 1.0;
	// the turned lap's slopes turned back
	vec2 slope = mix(n1 * vec2(1.0, -1.0), mat2(vec2(0.8, -0.6), vec2(0.6, 0.8)) * (n2 * vec2(1.0, -1.0)), patches);

	float tone = w_noise(p / 37.0) * 0.65 + w_noise(p / 9.0) * 0.35;
	vec3 col = alb * gain * (1.0 + (tone - 0.5) * macro);
	float rough = clamp(arm.g, 0.55, 1.0);

	if (track_wet > 0.005) {
		float lie = w_noise(p / 7.3 + 3.7) * 0.6 + w_noise(p / 2.1) * 0.4;
		// how high this stone stands against its neighbours (the scan's light stones are the worn tops)
		float top = clamp(dot(alb, vec3(0.3333)) / (tex_mean * 2.0), 0.0, 1.0);
		float soak = smoothstep(0.0, 0.45, track_wet * 1.25 - lie * 0.25);
		float film = smoothstep(0.0, 0.5, (track_wet - FILM_FROM) * 1.5 + (lie - 0.5) * 0.5 - top * 0.12);
		float pool = smoothstep(0.0, 0.22, (track_wet - POOL_FROM) * 0.55 + lie - 0.72 - top * 0.05);
		float porous = clamp((rough - 0.5) / 0.4, 0.0, 1.0);
		col *= mix(1.0, mix(1.0, SOAKED, porous), soak);
		rough = mix(mix(rough, rough * 0.62, soak), 0.17, film);
		rough = mix(rough, 0.05, pool);
		slope *= mix(1.0, 0.3, film) * (1.0 - pool);
		if (track_rain > 0.02 && far < RING_M) {
			float near = 1.0 - smoothstep(RING_M * 0.5, RING_M, far);
			slope += w_ripple(p * 2.6, TIME) * track_rain * near * mix(0.12, 0.35, pool) * film;
		}
		// far off a film of water is never so still: the mirror blurs instead of sparkling
		rough = max(rough, 0.22 * smoothstep(60.0, 400.0, far));
	}

	vec3 n = normalize(v_n);
	n = n.y < 0.0 ? -n : n;
	n = normalize(n + vec3(slope.x, 0.0, slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = 0.0;
	SPECULAR = 0.5;
	AO = mix(1.0, arm.r, 0.7);
	AO_LIGHT_AFFECT = 0.2;
}
