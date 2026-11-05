// Chevrons running along +Z of a flat lane strip, painted on a road that has green.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color = vec4(0.18, 0.88, 0.44, 0.85);
// Chevrons passing a point per second. 0 keeps them still for reduced motion.
uniform float speed = 1.4;
uniform float repeats = 4.0;

void fragment() {
	float across = abs(UV.x - 0.5) * 2.0;
	float along = fract(UV.y * repeats - TIME * speed + across * 0.5);
	ALBEDO = tint.rgb;
	ALPHA = tint.a * step(along, 0.42) * step(across, 0.92);
}
