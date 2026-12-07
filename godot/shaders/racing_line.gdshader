shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
// The racing-line ribbon, as the website game draws it (game/racingLineFx.ts, after F1 25's dynamic line; the user,
// 2026-12-07: "use the same aesthetics that the website game uses"; rounded plates 2026-12-05 to 07): flat chevrons a
// few metres apart, solid colour with crisp edges, lime / yellow / orange / red from what the car needs now.
// UV = (across 0..1, distance along the line); UV2 = (target speed m/s, planned colour 0 go .. 1 lift .. 2 brake).

uniform float car_s = -1000000.0;
uniform float speed = 0.0;
uniform float line_length = 5000.0;
uniform float brake = 9.0;
uniform float opacity = 0.94;
// the ribbon's width (m): RacingLineFx.WIDTH
uniform float width = 1.7;

// one chevron every CHEVRON_M m along the line, CHEVRON_DEPTH m deep
const float CHEVRON_M = 4.2;
const float CHEVRON_DEPTH = 1.05;
// the dynamic colours are judged from the car's speed this far ahead (m); beyond it the line's plan shows
const float LOOKAHEAD_M = 320.0;
// F1 25's palette: lime to go, yellow to lift, orange to red to brake
const vec3 GO = vec3(0.62, 1.0, 0.08);
const vec3 LIFT = vec3(1.0, 0.86, 0.05);
const vec3 ORANGE = vec3(1.0, 0.45, 0.02);
const vec3 BRAKE = vec3(0.98, 0.06, 0.08);

varying float v_depth;

void vertex() {
	vec4 mv = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	v_depth = -mv.z;
}

void fragment() {
	// distance ahead of the car along the line (wraps at the line)
	float ahead = mod(UV.y - car_s + line_length, line_length);
	// the plan: 0 go .. 1 lift .. 2 brake
	float k = UV2.y;
	if (ahead < LOOKAHEAD_M) {
		// deceleration needed to be at this point's target speed (share of the car's braking)
		float need = max(0.0, speed * speed - UV2.x * UV2.x) / (2.0 * max(ahead, 4.0)) / brake;
		float dyn = need > 0.62 ? 2.0 : (need > 0.25 ? mix(1.0, 2.0, (need - 0.25) / 0.37) : (need > 0.06 ? 1.0 : 0.0));
		// blend into the plan at the end of the look-ahead
		k = mix(dyn, UV2.y, smoothstep(LOOKAHEAD_M * 0.7, LOOKAHEAD_M, ahead));
	}
	vec3 col = k < 1.0 ? mix(GO, LIFT, k) : (k < 1.5 ? mix(LIFT, ORANGE, (k - 1.0) * 2.0) : mix(ORANGE, BRAKE, (k - 1.5) * 2.0));
	// a flat chevron pointing along the line: its leading edge swept back by 0.8 m per metre out from the middle,
	// CHEVRON_DEPTH deep, crisp edges
	float xm = abs(UV.x - 0.5) * width;
	float p = mod(UV.y + xm * 0.8, CHEVRON_M);
	float aa = max(fwidth(p), 0.001) * 1.2;
	float chevron = smoothstep(0.0, aa, p) * (1.0 - smoothstep(CHEVRON_DEPTH - aa, CHEVRON_DEPTH, p));
	// the outer tips cut square, a little in from the strip's edge
	float edge = 1.0 - smoothstep(width * 0.5 - 0.08 - fwidth(xm), width * 0.5 - 0.08, xm);
	// far away the chevrons are smaller than a pixel: one even strip there instead of flicker
	float far_k = smoothstep(0.35, 0.9, aa);
	float a = mix(chevron, 0.42, far_k) * edge;
	// a light gradient front to back, as a painted marking catches the sun
	vec3 rgb = col * (1.05 + 0.15 * (1.0 - p / CHEVRON_DEPTH));
	// not under the car's nose, nor just behind it (the chase camera showed a big chevron beside the car there; full
	// again 30 m back, for the look-back view), and fading into the distance
	float behind = line_length - ahead;
	a *= (behind > 30.0 ? smoothstep(3.0, 9.0, ahead) : smoothstep(10.0, 30.0, behind)) * (1.0 - smoothstep(240.0, 400.0, v_depth));
	ALBEDO = rgb;
	ALPHA = clamp(a * opacity, 0.0, 1.0);
}
