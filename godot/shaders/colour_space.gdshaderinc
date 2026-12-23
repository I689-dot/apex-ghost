// A colour factor in the space the renderer shades in. Forward+ (the PC) shades in linear light: a factor is used as it
// is. The Compatibility renderer (phones) shades in sRGB: its colour textures and source_color uniforms are not made
// linear and its output is not encoded (measured off-screen 2026-12-22, a quad unshaded: ALBEDO 0.25 wrote 64 / 255
// there, 137 on Forward+; a source_color uniform of 0.537 wrote 137 on both). A factor worked out in linear light (a
// tint, a shading) is applied there as its sRGB encoding, as a StandardMaterial3D's albedo_color is; applied as it was,
// the lawn's grass shells came out at 0.42 of the flat lawn's red and 0.63 of its green on a phone: a dark, saturated
// disc round the car whose edge moved with it (the user, 2026-12-22).
vec3 colour_factor(vec3 f) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// (the sRGB curve, as SpaLook._enc; above 1 too: the shells' light tips go to 1.3)
	vec3 x = max(f, vec3(0.0));
	return mix(x * 12.92, 1.055 * pow(x, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), x));
#else
	return f;
#endif
}

// A colour texture's texel in linear light: on a phone the texture comes as it is stored, sRGB (see above).
vec3 colour_texel(vec3 t) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return mix(t / 12.92, pow((t + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), t));
#else
	return t;
#endif
}
