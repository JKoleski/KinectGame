// Glowing orb behind a thrown item. The body fills `body` of the quad's radius and the rest is glow, so the quad is larger than the hit circle.
// The bright rim is what outlines the item on both dark and light backgrounds.
shader_type canvas_item;
render_mode blend_mix, unshaded;

uniform vec4 glow_color : source_color = vec4(1.0, 0.6, 0.2, 1.0);
uniform float body = 0.7;
uniform float body_opacity = 0.16;
// Set to 0 under reduced motion.
uniform float pulse_amount = 0.05;
uniform float pulse_speed = 2.4;
uniform float phase = 0.0;

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float pulse = 1.0 + sin(TIME * pulse_speed + phase) * pulse_amount;
	float r = d / (body * pulse);
	float inside = 1.0 - smoothstep(0.97, 1.03, r);
	float fill = body_opacity * inside;
	float rim = pow(clamp(r, 0.0, 1.0), 5.0) * inside;
	float outside = max(r - 1.0, 0.0);
	float halo = exp(-outside * 7.0) * (1.0 - inside) * 0.55 * (1.0 - smoothstep(0.92, 1.0, d));
	float alpha = clamp(fill + rim * 0.9 + halo, 0.0, 1.0);
	vec3 colour = mix(glow_color.rgb, vec3(1.0), rim * 0.35);
	COLOR = vec4(colour, alpha);
}
