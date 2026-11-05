// Extra-graphics pass drawn over a prop as its material_overlay: a rim light
// in the category colour, and for a burning cut piece a warm emissive fire.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;

uniform vec4 rim_color : source_color = vec4(1.0, 0.54, 0.16, 1.0);
uniform float rim_strength = 0.55;
uniform float rim_power = 2.6;
uniform vec4 fire_color : source_color = vec4(1.0, 0.42, 0.08, 1.0);
uniform float fire_amount = 0.0;
// 1 lets the fire flicker, 0 holds it steady for reduced motion.
uniform float flicker = 1.0;
uniform float phase = 0.0;

void fragment() {
	float facing = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float rim = pow(1.0 - facing, rim_power) * rim_strength;
	// Slow sines, at most about 1.3 Hz, so the fire wavers without strobing.
	float wave = 0.5 + 0.25 * sin(TIME * 5.3 + phase + VERTEX.y * 3.0)
		+ 0.25 * sin(TIME * 8.1 + phase * 1.7 - VERTEX.y * 5.0);
	float flame = fire_amount * mix(0.7, 0.45 + 0.55 * wave, flicker);
	ALBEDO = rim_color.rgb * rim + fire_color.rgb * flame * (0.4 + 0.6 * (1.0 - facing));
	ALPHA = 1.0;
}
