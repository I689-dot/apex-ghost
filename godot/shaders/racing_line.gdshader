shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
// The racing-line ribbon: flat rounded plates along the line, as the F1 games draw it (the user, 2026-12-05: "more
// modern", the references' plates; chevrons before), coloured from what the car needs now.
// UV = (across 0..1, distance along the line); UV2 = (target speed m/s, planned colour 0 go .. 1 lift .. 2 brake).

uniform float car_s = -1000000.0;
uniform float speed = 0.0;
uniform float line_length = 5000.0;
uniform float brake = 9.0;
uniform float opacity = 0.82;

varying float v_depth;

void vertex() {
	vec4 mv = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	v_depth = -mv.z;
}

void fragment() {
	float ahead = mod(UV.y - car_s + line_length, line_length);
	float k = UV2.y;
	if (ahead < 320.0) {
		// deceleration needed to be at this point's target speed (share of the car's braking)
		float need = max(0.0, speed * speed - UV2.x * UV2.x) / (2.0 * max(ahead, 4.0)) / brake;
		float dyn = need > 0.62 ? 2.0 : (need > 0.25 ? mix(1.0, 2.0, (need - 0.25) / 0.37) : (need > 0.06 ? 1.0 : 0.0));
		// blend into the plan at the end of the look-ahead
		k = mix(dyn, UV2.y, smoothstep(224.0, 320.0, ahead));
	}
	vec3 go = vec3(0.10, 0.85, 0.30);
	vec3 lift = vec3(1.0, 0.72, 0.05);
	vec3 brk = vec3(1.0, 0.10, 0.12);
	vec3 col = k < 1.0 ? mix(go, lift, k) : mix(lift, brk, k - 1.0);
	// a plate every PERIOD m, PLATE m long and three quarters of the ribbon wide, its corners rounded; crisp edges
	// (anti-aliased by the pixel's footprint), a little brighter along its middle
	const float PERIOD = 4.0;
	const float PLATE = 1.6;
	const float HALF_W = 0.75;
	const float ROUND = 0.12;
	float x = abs(UV.x - 0.5) * 2.0 * (1.1 * 0.5);
	float along = abs(mod(UV.y, PERIOD) - PLATE * 0.5 - (PERIOD - PLATE) * 0.5);
	vec2 q = vec2(x, along) - vec2(HALF_W * 0.55 - ROUND, PLATE * 0.5 - ROUND);
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - ROUND;
	float aa = max(fwidth(d), 0.002);
	float plate = 1.0 - smoothstep(-aa, aa, d);
	float shine = 1.0 + 0.18 * (1.0 - smoothstep(0.0, HALF_W * 0.55, x));
	// far away the plates merge: a faint continuous line keeps the way readable
	float far_k = smoothstep(60.0, 160.0, v_depth);
	float body = 1.0 - smoothstep(HALF_W * 0.35, HALF_W * 0.55, x);
	float a = mix(plate * 0.92, body * 0.5, far_k);
	// not under the car's nose, and fading into the distance
	a *= smoothstep(2.5, 9.0, ahead < line_length - 30.0 ? ahead : 99.0) * (1.0 - smoothstep(260.0, 420.0, v_depth));
	ALBEDO = col * 1.15 * mix(shine, 1.0, far_k);
	ALPHA = clamp(a * opacity, 0.0, 1.0);
}
