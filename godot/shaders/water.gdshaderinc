// What the wet surfaces share (road_surface.gdshader, puddle_ssr.gdshader): value noise, the rings of raindrops, and a
// screen-space reflection for a transparent surface (the engine's own runs on opaque ones only).

float w_hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

float w_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(w_hash(i), w_hash(i + vec2(1.0, 0.0)), f.x), mix(w_hash(i + vec2(0.0, 1.0)), w_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// the slope (x, z) raindrops give still water at p (in cells: one drop a cell at a time, at a random place and moment,
// its ring spreading and dying away)
vec2 w_ripple(vec2 p, float t) {
	vec2 cell = floor(p);
	vec2 n = vec2(0.0);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 c = cell + vec2(float(x), float(y));
			float beat = t * 1.3 + w_hash(c + 3.1);
			// another place each time
			vec2 k = c + floor(beat) * 17.0;
			vec2 d = p - c - vec2(w_hash(k), w_hash(k + 7.3));
			float r = length(d);
			float phase = fract(beat);
			float from_ring = r - phase * 0.9;
			float w = smoothstep(0.1, 0.0, abs(from_ring)) * (1.0 - phase) * (1.0 - phase);
			n += d / max(r, 1e-3) * w * sin(from_ring * 45.0);
		}
	}
	return n;
}

vec3 w_view_at(vec2 uv, float depth, mat4 inv_proj) {
	vec4 p = inv_proj * vec4(uv * 2.0 - 1.0, depth, 1.0);
	return p.xyz / p.w;
}

// What a mirror at pos (view space) shows along dir: the screen's colour, and in alpha how far to trust it (0: nothing
// found, off the screen). Steps that lengthen with distance, a start jittered per pixel (TAA smooths it) and a few
// halvings onto the surface; a hit must lie within the last step behind what the depth shows, else the ray went past
// behind something (a car's wheel mirrored as a wall).
vec4 w_reflect(vec3 pos, vec3 dir, vec2 pixel, mat4 proj, mat4 inv_proj, sampler2D depth_tex, sampler2D screen_tex) {
	const int STEPS = 28;
	float len = 0.12 * (0.6 + 0.8 * fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715)))));
	vec3 p = pos;
	for (int i = 0; i < STEPS; i++) {
		vec3 last = p;
		p += dir * len;
		if (p.z > -0.05) {
			return vec4(0.0);
		}
		vec4 c = proj * vec4(p, 1.0);
		vec2 uv = c.xy / c.w * 0.5 + 0.5;
		if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
			return vec4(0.0);
		}
		float gap = w_view_at(uv, textureLod(depth_tex, uv, 0.0).r, inv_proj).z - p.z;
		if (gap > 0.0 && gap < len * 1.5 + 0.1) {
			vec3 a = last;
			vec3 b = p;
			for (int k = 0; k < 4; k++) {
				vec3 m = (a + b) * 0.5;
				vec4 cm = proj * vec4(m, 1.0);
				vec2 um = cm.xy / cm.w * 0.5 + 0.5;
				if (w_view_at(um, textureLod(depth_tex, um, 0.0).r, inv_proj).z > m.z) {
					b = m;
					uv = um;
				} else {
					a = m;
				}
			}
			vec2 edge = smoothstep(vec2(0.0), vec2(0.08), uv) * smoothstep(vec2(0.0), vec2(0.08), 1.0 - uv);
			return vec4(min(textureLod(screen_tex, uv, 0.0).rgb, vec3(12.0)), edge.x * edge.y);
		}
		len *= 1.22;
	}
	return vec4(0.0);
}
